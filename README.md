# Stark Shell

A Hyprland setup: a full-screen dashboard with a mechanical dragon that eats your cursor,
windows that place themselves, and macOS-style keys.

![The dragon chasing the cursor](docs/dragon.gif)

![Stark Dash](docs/dashboard.jpg)

## What you get

- **Stark Dash** (`Ctrl+Super+D`): weather, Gmail, Google Calendar, GitHub, website uptime,
  reminders, flights, notes and an AI chat.
- **The dragon:** it beats its wings in the AI panel, breathes pixel fire at your cursor and eats it.
  Move the mouse to get it back.
- **Four windows a screen:** a fifth opens on a new screen. Drag one to a corner to rearrange.
- **macOS-style keys:** `Super` works like Cmd, plus screenshot thumbnails.
- **Title bars** (optional): red, grey and orange buttons in `hypr/bars.lua`.

This repository does not include a top bar, launcher or lockscreen; use the ones you like.

## Screenshots

Sample data throughout.

![Four windows placed automatically](docs/tiling.jpg)

The next three show the shell on the author's machine. It is **not part of this repository**.

| Launcher | Deck | Session menu |
|---|---|---|
| ![Launcher](docs/launcher.jpg) | ![Deck](docs/deck.jpg) | ![Session menu](docs/power.jpg) |

## Install

Needs Arch Linux (or similar) with Hyprland using a **Lua** config, developed on 0.57.

    sudo pacman -S python python-dateutil firefox curl grim slurp wl-clipboard jq python-gobject gtk3
    git clone https://github.com/hisyamstark/stark-shell.git
    cd stark-shell && ./install.sh

The window layout and key files **replace your own tiling layout and many Super shortcuts**.
Read `hypr/` first. To undo, restore `~/.config/hypr/hyprland.lua.pre-stark` and run
`systemctl --user disable --now stark-dash`.

## Set up the dashboard

Settings live in `~/.config/stark-dash/config.json`, on your machine only:

    { "city": "London", "sites": ["https://example.com"] }

- **Mail and calendar:** click *Account* on the panel. Gmail uses an app password; the calendar
  uses its secret iCal address. Never commit that file.
- **GitHub:** sign in once with `gh auth login`.
- **AI chat:** needs the [Claude Code](https://claude.com/claude-code) command `claude`.

The server listens on `127.0.0.1` only.

## Title bars

Build the `hyprbars` plugin to `~/.local/lib/hyprbars.so`, then add
`dofile(os.getenv("HOME") .. "/.config/hypr/stark/bars.lua")` to `hyprland.lua`.

## Test

    python3 dashboard/test_server.py
