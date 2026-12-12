#!/bin/sh
# Opens the dashboard window. A second call while it is open does nothing.
# "run.sh login" also gives the server this session's environment and shows the dashboard.
if [ "$1" = login ]; then
  systemctl --user import-environment HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY XDG_CURRENT_DESKTOP
  systemctl --user restart stark-dash
  (
    i=0
    until hyprctl clients -j | grep -q '"class": "stark-dash"'; do
      i=$((i + 1)); [ "$i" -gt 150 ] && exit 1
      sleep 0.2
    done
    hyprctl monitors -j | grep -q '"name": "special:dash"' ||
      hyprctl dispatch 'hl.dsp.workspace.toggle_special("dash")'
  ) &
fi
dir="$HOME/.local/share/stark-dash"
mkdir -p "$dir/ff"
exec 9>"$dir/lock"
flock -n 9 || exit 0
cat >"$dir/ff/user.js" <<'EOF'
user_pref("signon.rememberSignons", false);
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
user_pref("signon.autofillForms", false);
user_pref("toolkit.startup.max_resumed_crashes", -1);
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.startup.homepage_override.mstone", "ignore");
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);
user_pref("trailhead.firstrun.didSeeAboutWelcome", true);
user_pref("termsofuse.bypassNotification", true);
EOF
# the window is kept out of fullscreen (so the top bar shows), which would otherwise bring back Firefox's toolbars
mkdir -p "$dir/ff/chrome"
echo '#navigator-toolbox, #sidebar-main, #sidebar-box { display: none !important; }' >"$dir/ff/chrome/userChrome.css"
i=0
until curl -sf -o /dev/null http://127.0.0.1:8737/; do
  i=$((i + 1)); [ "$i" -gt 50 ] && exit 1
  sleep 0.2
done
exec firefox --no-remote --profile "$dir/ff" --name stark-dash --kiosk http://127.0.0.1:8737/
