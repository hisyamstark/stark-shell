#!/bin/sh
# Installs Stark Shell for the current user. Needs no root; keeps a backup of hyprland.lua.
set -eu
src=$(cd "$(dirname "$0")" && pwd)
conf="${XDG_CONFIG_HOME:-$HOME/.config}"
main="$conf/hypr/hyprland.lua"
[ -f "$main" ] || { echo "No $main: Stark Shell needs Hyprland with a Lua config."; exit 1; }
for c in python3 firefox curl; do command -v "$c" >/dev/null || { echo "Please install $c first."; exit 1; }; done
python3 -c 'import dateutil' 2>/dev/null || { echo "Please install python-dateutil first."; exit 1; }

share="$HOME/.local/share/stark-shell"
mkdir -p "$share/dashboard" "$conf/hypr/stark" "$conf/systemd/user" "$HOME/.local/bin"
cp "$src"/dashboard/server.py "$src"/dashboard/index.html "$src"/dashboard/run.sh "$src"/dashboard/hypr-dash.lua "$share/dashboard/"
cp "$src"/hypr/* "$conf/hypr/stark/"
cp "$src"/dashboard/stark-dash.service "$conf/systemd/user/"
[ -e "$HOME/.local/bin/shot-preview" ] || cp "$src"/bin/shot-preview "$HOME/.local/bin/"
chmod +x "$share/dashboard/run.sh"

[ -e "$main.pre-stark" ] || cp "$main" "$main.pre-stark"
add() { grep -qF "$1" "$main" || printf '%s\n' "$1" >>"$main"; }
add 'dofile(os.getenv("HOME") .. "/.config/hypr/stark/onepage.lua")'
add 'dofile(os.getenv("HOME") .. "/.config/hypr/stark/macos.lua")'
add 'dofile(os.getenv("HOME") .. "/.local/share/stark-shell/dashboard/hypr-dash.lua")'

systemctl --user daemon-reload 2>/dev/null && systemctl --user enable --now stark-dash 2>/dev/null || echo "Start the server later: systemctl --user enable --now stark-dash"
echo "Done. Log out and back in, then press Ctrl+Super+D."
