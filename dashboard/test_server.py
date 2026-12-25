import json, os, tempfile, threading, unittest, urllib.request
from datetime import date

os.environ["HOME"] = tempfile.mkdtemp()
import server  # noqa: E402  (paths are read from HOME at import)


def ics(body):
    return f"BEGIN:VCALENDAR\r\n{body}\r\nEND:VCALENDAR\r\n"


class Calendar(unittest.TestCase):
    def test_single_allday_recurring(self):
        text = ics("\r\n".join([
            "BEGIN:VEVENT", "UID:a", "DTSTART:20260302T090000", "SUMMARY:Call\\, mum",
            "BEGIN:VALARM", "SUMMARY:alarm text", "END:VALARM", "END:VEVENT",
            "BEGIN:VEVENT", "UID:b", "DTSTART;VALUE=DATE:20260303", "SUMMARY:Holiday", "END:VEVENT",
            "BEGIN:VEVENT", "UID:c", "DTSTART;TZID=Asia/Singapore:20260105T100000",
            "RRULE:FREQ=WEEKLY;UNTIL=20261231T000000Z", "EXDATE;TZID=Asia/Singapore:20260309T100000",
            "SUMMARY:Standup", "END:VEVENT"]))
        got = server.parse_ical(text, days=14, today=date(2026, 3, 1))
        self.assertEqual([e["title"] for e in got], ["Call, mum", "Standup", "Holiday"])
        self.assertEqual(sum(e["title"] == "Standup" for e in got), 1)


class Http(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.srv = server.ThreadingHTTPServer(("127.0.0.1", 0), server.Handler)
        threading.Thread(target=cls.srv.serve_forever, daemon=True).start()
        cls.base = f"http://127.0.0.1:{cls.srv.server_port}"

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.srv.server_close()

    def status(self, path, headers, data=None):
        try:
            with urllib.request.urlopen(urllib.request.Request(self.base + path, data, headers)) as r:
                return r.status
        except urllib.error.HTTPError as e:
            return e.code

    def test_guards(self):
        self.assertEqual(self.status("/api/state", {}), 403)
        self.assertEqual(self.status("/api/state", {"X-Dash": "1", "Host": "evil.example"}), 403)
        self.assertEqual(self.status("/api/state", {"X-Dash": "1"}), 200)
        self.assertEqual(self.status("/api/open", {"X-Dash": "1"}, b'{"url":"https://evil.example"}'), 400)

    def test_setup_rejects_bad_input(self):
        post = lambda b: self.status("/api/setup", {"X-Dash": "1"}, json.dumps(b).encode())
        self.assertEqual(post({"ical_url": "file:///etc/passwd"}), 400)
        self.assertEqual(post({"gmail_user": "", "gmail_app_password": ""}), 400)
        self.assertEqual(server.config()["ical_url"], "")

    def test_site_health(self):
        up = server.check_site(self.base + "/")
        self.assertEqual((up["ok"], up["status"]), (True, 200))
        self.assertFalse(server.check_site(self.base + "/missing")["ok"])
        self.assertEqual(server.check_site("http://127.0.0.1:1/")["problem"], "cannot connect")

    def test_state(self):
        rem = {"id": "1", "text": "x", "due": "2026-01-01T10:00", "done": False}
        good = {"notes": "n", "reminders": [rem], "flights": []}
        post = lambda s: self.status("/api/state", {"X-Dash": "1"}, json.dumps(s).encode())
        self.assertEqual(post(good), 200)
        self.assertEqual(post({**good, "reminders": [{**rem, "due": "soon"}]}), 400)
        self.assertEqual(server.load_state()["reminders"], [rem])


class Launcher(unittest.TestCase):
    # --kiosk lays the page out for the whole screen; the window sits under the top bar, so its bottom got cut off
    def test_no_kiosk(self):
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "run.sh")) as f:
            self.assertNotIn("--kiosk", f.read())


if __name__ == "__main__":
    unittest.main()
