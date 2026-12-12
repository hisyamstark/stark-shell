#!/usr/bin/env python3
"""Stark Dash backend: local-only HTTP server for index.html."""
import imaplib, json, re, shutil, socket, ssl, subprocess, threading, time
import urllib.error, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from email import policy
from email.parser import BytesParser
from email.utils import parsedate_to_datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from zoneinfo import ZoneInfo

from dateutil.rrule import rrulestr

PORT = 8737
HERE = Path(__file__).resolve().parent
CONFIG = Path.home() / ".config/stark-dash/config.json"
STATE = Path.home() / ".local/share/stark-dash/state.json"
DEFAULT_CONFIG = {"city": "London", "gmail_user": "", "gmail_app_password": "", "ical_url": "",
                  "sites": []}
DEFAULT_STATE = {"notes": "", "reminders": [], "flights": []}
WHEN = re.compile(r"^(\d{4}-\d\d-\d\dT\d\d:\d\d)?$")
lock = threading.RLock()
cache = {}


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.touch(mode=0o600)
    tmp.chmod(0o600)
    tmp.write_text(json.dumps(data, indent=2))
    tmp.replace(path)


def config():
    if not CONFIG.exists():
        write_json(CONFIG, DEFAULT_CONFIG)
    return {**DEFAULT_CONFIG, **json.loads(CONFIG.read_text())}


def cached(key, ttl, fn):
    hit = cache.get(key)
    if hit and time.time() - hit[0] < ttl:
        return hit[1]
    value = fn()
    cache[key] = (time.time(), value)
    return value


# ---------- state ----------
def validate(s):
    def items(name, fields):
        rows = s[name]
        assert isinstance(rows, list) and len(rows) <= 200, name
        out = []
        for r in rows:
            row = {f: r[f] for f in fields}
            for f, v in row.items():
                assert isinstance(v, bool) if f == "done" else isinstance(v, str) and len(v) <= 500, f
                assert f not in ("due", "depart") or WHEN.match(v), f
            out.append(row)
        return out
    assert isinstance(s["notes"], str) and len(s["notes"]) <= 20000, "notes"
    return {"notes": s["notes"], "reminders": items("reminders", ["id", "text", "due", "done"]),
            "flights": items("flights", ["id", "code", "from", "to", "depart"])}


def load_state():
    with lock:
        if not STATE.exists():
            return json.loads(json.dumps(DEFAULT_STATE))
        try:
            data = json.loads(STATE.read_text())
            validate(data)
            return data
        except Exception:
            STATE.rename(STATE.with_name(f"state.bad-{int(time.time())}.json"))
            return json.loads(json.dumps(DEFAULT_STATE))


def save_state(new):
    new = validate(new)
    with lock:
        seen = {r["id"]: r for r in load_state()["reminders"] if r.get("notified")}
        for r in new["reminders"]:
            if seen.get(r["id"], {}).get("due") == r["due"]:
                r["notified"] = True
        write_json(STATE, new)


def reminder_loop():
    while True:
        try:
            with lock:
                state = load_state()
                now = datetime.now().strftime("%Y-%m-%dT%H:%M")
                due = [r for r in state["reminders"]
                       if r["due"] and r["due"] <= now and not r["done"] and not r.get("notified")]
                for r in due:
                    subprocess.run(["notify-send", "-u", "critical", "-a", "Stark Dash", "Reminder", "--", r["text"]],
                                   check=True, timeout=10)
                    r["notified"] = True
                if due:
                    write_json(STATE, state)
        except Exception as e:
            print("reminder:", e)
        time.sleep(20)


# ---------- weather, mail, calendar ----------
def get_json(url, params):
    with urllib.request.urlopen(url + "?" + urllib.parse.urlencode(params), timeout=10) as r:
        return json.load(r)


def weather():
    city = config()["city"]

    def fetch():
        found = get_json("https://geocoding-api.open-meteo.com/v1/search", {"name": city, "count": 1}).get("results")
        if not found:
            return {"error": f"City '{city}' not found. Change \"city\" in {CONFIG}"}
        data = get_json("https://api.open-meteo.com/v1/forecast", {
            "latitude": found[0]["latitude"], "longitude": found[0]["longitude"], "timezone": "auto",
            "current": "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day",
            "hourly": "temperature_2m,weather_code,precipitation_probability,is_day", "forecast_hours": 12,
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max", "forecast_days": 5})
        return {"city": found[0]["name"], **data}
    return cached(("weather", city), 900, fetch)


def fetch_mail(user, password):
    box = imaplib.IMAP4_SSL("imap.gmail.com", timeout=15)
    try:
        box.login(user, password.replace(" ", ""))
        total = int(box.select("INBOX", readonly=True)[1][0])
        unread = len(box.search(None, "UNSEEN")[1][0].split())
        messages = []
        if total:
            data = box.fetch(f"{max(1, total - 7)}:{total}",
                             "(FLAGS BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)])")[1]
            for i, part in enumerate(data):
                if not isinstance(part, tuple):
                    continue
                # FLAGS may arrive before or after the header literal
                tail = data[i + 1] if i + 1 < len(data) and isinstance(data[i + 1], bytes) else b""
                msg = BytesParser(policy=policy.default).parsebytes(part[1])
                row = {"unread": b"\\Seen" not in part[0] + tail}
                for key in ("from", "subject", "date"):
                    try:
                        row[key] = str(msg[key] or "")
                    except Exception:
                        row[key] = ""
                try:
                    row["date"] = parsedate_to_datetime(row["date"]).isoformat()
                except (ValueError, TypeError):
                    row["date"] = ""
                messages.append(row)
        return {"unread": unread, "messages": messages[::-1]}
    finally:
        box.logout()


def mail():
    c = config()
    if not (c["gmail_user"] and c["gmail_app_password"]):
        return {"setup": f"Add \"gmail_user\" and \"gmail_app_password\" to {CONFIG}. "
                         "Create the app password at myaccount.google.com/apppasswords."}

    return cached(("mail", c["gmail_user"], c["gmail_app_password"]), 60,
                  lambda: fetch_mail(c["gmail_user"], c["gmail_app_password"]))


def ical_time(params, value):
    """Return (datetime, all_day). All-day values stay naive; timed values are aware."""
    if len(value) == 8:
        return datetime.strptime(value, "%Y%m%d"), True
    dt = datetime.strptime(value.rstrip("Z"), "%Y%m%dT%H%M%S")
    if value.endswith("Z"):
        return dt.replace(tzinfo=timezone.utc), False
    try:
        return dt.replace(tzinfo=ZoneInfo(params["TZID"])), False
    except (KeyError, ValueError, OSError):
        return dt.astimezone(), False


def parse_ical(text, days=14, today=None):
    text = re.sub(r"\r?\n[ \t]", "", text)
    events, stack, ev = [], [], None
    for line in text.splitlines():
        m = re.match(r'^([A-Za-z-]+)((?:;[^=;:]+=(?:"[^"]*"|[^;:]*))*):(.*)$', line)
        if not m:
            continue
        name, raw, value = m.group(1).upper(), m.group(2), m.group(3)
        if name == "BEGIN":
            stack.append(value)
            if value == "VEVENT":
                ev = {"EXDATE": []}
        elif name == "END":
            if stack:
                stack.pop()
            if value == "VEVENT" and ev is not None:
                events.append(ev)
                ev = None
        elif ev is not None and stack and stack[-1] == "VEVENT":
            params = {k: v.strip('"') for k, v in re.findall(r';([^=;:]+)=("[^"]*"|[^;:]*)', raw)}
            if name == "EXDATE":
                ev["EXDATE"] += [(params, v) for v in value.split(",")]
            else:
                ev[name] = (params, value)

    start = datetime.combine(today or date.today(), datetime.min.time())
    lo, hi = start.astimezone(), (start + timedelta(days=days)).astimezone()

    def local(d):
        return d.astimezone()

    moved = {(e.get("UID", ({}, ""))[1], local(ical_time(*e["RECURRENCE-ID"])[0]))
             for e in events if "RECURRENCE-ID" in e}
    out = []
    for e in events:
        try:
            if "DTSTART" not in e or e.get("STATUS", ({}, ""))[1] == "CANCELLED":
                continue
            first, all_day = ical_time(*e["DTSTART"])
            length = ical_time(*e["DTEND"])[0] - first if "DTEND" in e else timedelta(days=1 if all_day else 0)
            uid = e.get("UID", ({}, ""))[1]
            if "RRULE" in e and "RECURRENCE-ID" not in e:
                rule = e["RRULE"][1]
                # dateutil requires UNTIL to be UTC exactly when DTSTART is aware
                rule = re.sub(r"UNTIL=(\d{8})(T\d{6})?Z?", lambda m: "UNTIL=" + m[1] + (m[2] or "T235959") +
                              ("" if all_day else "Z"), rule)
                skip = {local(ical_time(*x)[0]) for x in e["EXDATE"]}
                lo_r = lo.replace(tzinfo=None) if all_day else lo
                hi_r = hi.replace(tzinfo=None) if all_day else hi
                starts = [s for s in rrulestr(rule, dtstart=first).between(lo_r - length, hi_r, inc=True)
                          if local(s) not in skip and (uid, local(s)) not in moved]
            else:
                starts = [first]
            title = re.sub(r"\\(.)", lambda m: " " if m[1] in "nN" else m[1], e.get("SUMMARY", ({}, "Untitled"))[1])
            for s in starts:
                begin, end = local(s), local(s + length)
                if begin < hi and (end > lo or begin >= lo):
                    shown = max(begin, lo)
                    out.append({"title": title, "start": shown.strftime("%Y-%m-%dT%H:%M"), "all_day": all_day,
                                "end": end.strftime("%Y-%m-%dT%H:%M")})
        except (ValueError, TypeError, OverflowError) as err:
            print("calendar: skipped event:", err)
    return sorted(out, key=lambda x: (x["start"], not x["all_day"]))


def fetch_calendar(url):
    with urllib.request.urlopen(url, timeout=15) as r:
        text = r.read(5_000_000).decode("utf-8", "replace")
    assert "BEGIN:VCALENDAR" in text, "that address is not a calendar"
    return {"events": parse_ical(text)}


def calendar():
    url = config()["ical_url"]
    if not url:
        return {"setup": f"Add \"ical_url\" to {CONFIG}. In Google Calendar: Settings, your calendar, "
                         "\"Secret address in iCal format\"."}
    if not url.startswith("https://"):
        return {"error": "ical_url must start with https://"}

    return cached(("calendar", url, date.today()), 300, lambda: fetch_calendar(url))


def setup(body):
    """Save mail or calendar access, only after it has been shown to work."""
    if "ical_url" in body:
        new = {"ical_url": body["ical_url"].strip()}
        assert new["ical_url"].startswith("https://"), "the address must start with https://"
        try:
            fetch_calendar(new["ical_url"])
        except (OSError, ValueError):
            return {"error": "Could not read that address. Copy the whole secret iCal address."}
    else:
        new = {"gmail_user": body["gmail_user"].strip(), "gmail_app_password": body["gmail_app_password"].strip()}
        assert all(new.values()) and all(v.isascii() for v in new.values()), "both fields are needed"
        try:
            fetch_mail(new["gmail_user"], new["gmail_app_password"])
        except imaplib.IMAP4.error:
            return {"error": "Google rejected the sign-in. Use an app password, not your normal password."}
    with lock:
        write_json(CONFIG, {**config(), **new})
    return {"ok": True}


# ---------- websites and GitHub ----------
def fetch_json(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "stark-dash"}), timeout=10) as r:
        return json.load(r)


def check_site(url):
    host = urllib.parse.urlsplit(url).hostname
    row = {"url": url, "host": host, "ok": False, "status": None, "ms": None, "cert_days": None, "problem": ""}
    start = time.time()
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "stark-dash"}), timeout=8) as r:
            row["status"] = r.status
    except urllib.error.HTTPError as e:
        row["status"] = e.code
    except OSError as e:
        reason = getattr(e, "reason", e)
        row["problem"] = "certificate problem" if isinstance(reason, ssl.SSLError) else "cannot connect"
        return row
    row["ms"] = round((time.time() - start) * 1000)
    row["ok"] = row["status"] < 400
    if url.startswith("https://"):
        try:
            with socket.create_connection((host, 443), timeout=8) as raw:
                with ssl.create_default_context().wrap_socket(raw, server_hostname=host) as tls:
                    ends = ssl.cert_time_to_seconds(tls.getpeercert()["notAfter"])
            row["cert_days"] = int((ends - time.time()) // 86400)
        except (OSError, KeyError, ValueError):
            row["problem"] = "certificate not readable"
    return row


def sites():
    urls = [u for u in config()["sites"] if u.startswith(("https://", "http://"))]

    def fetch():
        with ThreadPoolExecutor(4) as pool:
            return {"sites": list(pool.map(check_site, urls))}
    return cached(("sites", *urls), 60, fetch)


REPOS = """{viewer{login repositories(first:5, ownerAffiliations:OWNER, orderBy:{field:PUSHED_AT, direction:DESC}){nodes{
  name url pushedAt issues(states:OPEN){totalCount} pullRequests(states:OPEN){totalCount}
  defaultBranchRef{target{... on Commit{messageHeadline statusCheckRollup{state}}}}}}}}"""


def gh(*args):
    run = subprocess.run(["gh", "api", *args], capture_output=True, text=True, timeout=20)
    if run.returncode:
        raise RuntimeError(run.stderr.strip()[-200:] or "gh failed")
    return json.loads(run.stdout)


def github():
    def fetch():
        me = gh("graphql", "-f", f"query={REPOS}")["data"]["viewer"]
        repos = []
        for r in me["repositories"]["nodes"]:
            head = (r["defaultBranchRef"] or {}).get("target") or {}
            repos.append({"name": r["name"], "url": r["url"], "pushed": r["pushedAt"],
                          "issues": r["issues"]["totalCount"], "prs": r["pullRequests"]["totalCount"],
                          "message": head.get("messageHeadline", ""),
                          "checks": (head.get("statusCheckRollup") or {}).get("state")})
        try:
            service = fetch_json("https://www.githubstatus.com/api/v2/status.json")["status"]
        except (OSError, KeyError, ValueError):
            service = {"indicator": "unknown", "description": "GitHub status unavailable"}
        return {"login": me["login"], "unread": len(gh("notifications")), "service": service, "repos": repos}
    return cached("github", 120, fetch)


# ---------- AI and links ----------
def ai(body):
    turns = [f"{'User' if m['role'] == 'user' else 'Assistant'}: {str(m['text'])[:4000]}"
             for m in body["messages"][-10:]]
    system_prompt = ("You are the assistant inside a personal desktop dashboard. Answer briefly in plain text, "
                     f"no markdown. It is now {datetime.now():%A %d %B %Y, %H:%M}.")
    run = subprocess.run(
        [shutil.which("claude") or str(Path.home() / ".local/bin/claude"), "-p", "--safe-mode", "--tools", "", "--strict-mcp-config",
         "--no-session-persistence", "--model", "sonnet", "--system-prompt", system_prompt],
        input="\n\n".join(turns), capture_output=True, text=True, timeout=120, cwd="/tmp")
    if run.returncode:
        return {"error": (run.stderr or run.stdout).strip()[-300:] or "The assistant did not answer."}
    return {"reply": run.stdout.strip()}


def hypr(*args):
    return subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=5, check=True).stdout


def hide_dash():
    if any(m.get("specialWorkspace", {}).get("name") == "special:dash" for m in json.loads(hypr("monitors", "-j"))):
        hypr("dispatch", 'hl.dsp.workspace.toggle_special("dash")')


def open_link(body):
    """Open a whitelisted page in the normal browser and hide the dashboard so it is visible."""
    url = body["url"]
    assert url.startswith(("https://mail.google.com/", "https://www.google.com/travel/flights",
                           "https://myaccount.google.com/apppasswords", "https://calendar.google.com/",
                           "https://github.com/")) or url in config()["sites"], "url not allowed"
    subprocess.Popen(["xdg-open", url], start_new_session=True)
    hide_dash()
    return {"ok": True}


GET = {"github": github, "sites": sites, "weather": weather, "mail": mail,
       "calendar": calendar, "state": load_state}
POST = {"state": lambda b: save_state(b) or {"ok": True}, "ai": ai, "open": open_link, "setup": setup}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, code, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def allowed(self):
        # Host check blocks DNS rebinding; the custom header blocks cross-site requests.
        ok = self.headers.get("Host") == f"127.0.0.1:{self.server.server_port}" and (
            not self.path.startswith("/api/") or self.headers.get("X-Dash") == "1")
        if not ok:
            self.send(403, {"error": "forbidden"})
        return ok

    def do_GET(self):
        if not self.allowed():
            return
        if self.path == "/":
            return self.send(200, (HERE / "index.html").read_bytes(), "text/html; charset=utf-8")
        fn = GET.get(self.path.removeprefix("/api/"))
        if not fn:
            return self.send(404, {"error": "not found"})
        try:
            self.send(200, fn())
        except Exception as e:
            self.send(500, {"error": f"{type(e).__name__}: {e}"[:300]})

    def do_POST(self):
        if not self.allowed():
            return
        fn = POST.get(self.path.removeprefix("/api/"))
        if not fn:
            return self.send(404, {"error": "not found"})
        try:
            size = int(self.headers.get("Content-Length", 0))
            assert 0 < size <= 262144, "bad size"
            body = json.loads(self.rfile.read(size))
            self.send(200, fn(body))
        except (AssertionError, KeyError, TypeError, ValueError) as e:
            self.send(400, {"error": f"invalid request: {e}"[:300]})
        except Exception as e:
            self.send(500, {"error": f"{type(e).__name__}: {e}"[:300]})


if __name__ == "__main__":
    config()
    threading.Thread(target=reminder_loop, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
