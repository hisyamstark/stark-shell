-- macOS-style keybindings for Hyprland 0.57+ Lua (SUPER = Cmd, ALT = Option).

local HOME  = os.getenv("HOME") or ""
local TERMS = { kitty = true }
local REP   = { repeating = true }

local function bind(keys, action, opts)
    hl.unbind(keys)
    if opts then
        hl.bind(keys, action, opts)
    else
        hl.bind(keys, action)
    end
end

local function active_class()
    local w = hl.get_active_window()
    return (w and w.class) or ""
end

local function is_term()
    return TERMS[active_class():lower()] == true
end

local function send(mods, key)
    hl.dispatch(hl.dsp.send_shortcut({ mods = mods, key = key, window = "activewindow" }))
end

local function send_fn(mods, key)
    return function() send(mods, key) end
end

-- Unbind legacy SUPER bindings not overwritten below (bind() unbinds the rest).
for _, k in ipairs({
    "SUPER + J", "SUPER + E",
    "SUPER + SHIFT + L", "SUPER + SHIFT + S", "SUPER + SHIFT + E",
    "SUPER + left", "SUPER + right", "SUPER + up", "SUPER + down",
    "SUPER + SHIFT + left", "SUPER + SHIFT + right", "SUPER + SHIFT + up", "SUPER + SHIFT + down",
}) do
    hl.unbind(k)
end
for i = 0, 9 do
    hl.unbind("SUPER + SHIFT + " .. i)
end

-- App shortcuts: Cmd + key -> Ctrl + key (terminal overrides where needed).
local term_shift = { C = true, V = true, T = true, W = true, N = true, F = true }
local repeat_cmd = { Z = true, V = true, D = true, G = true, equal = true, minus = true }

for _, k in ipairs({
    "C", "X", "V", "A", "Z", "S", "O", "N", "T", "W",
    "R", "F", "G", "P", "L", "D", "B", "I", "U", "K",
    "equal", "minus", "comma",
}) do
    local fn
    if k == "K" then
        fn = function() send("CTRL", is_term() and "L" or "K") end
    elseif term_shift[k] then
        fn = function() send(is_term() and "CTRL SHIFT" or "CTRL", k) end
    else
        fn = send_fn("CTRL", k)
    end
    bind("SUPER + " .. k, fn, repeat_cmd[k] and REP or nil)
end

for i = 0, 9 do
    local k = tostring(i)
    bind("SUPER + " .. k, send_fn("CTRL", k))
end

bind("SUPER + bracketleft",  send_fn("ALT", "Left"))
bind("SUPER + bracketright", send_fn("ALT", "Right"))

for _, k in ipairs({ "Z", "T", "N", "R", "F", "P" }) do
    bind("SUPER + SHIFT + " .. k, send_fn("CTRL SHIFT", k), k == "Z" and REP or nil)
end

-- Text navigation and deletion.
for _, m in ipairs({
    { "SUPER + Left",          "",           "Home" },
    { "SUPER + Right",         "",           "End" },
    { "SUPER + Up",            "CTRL",       "Home" },
    { "SUPER + Down",          "CTRL",       "End" },
    { "SUPER + SHIFT + Left",  "SHIFT",      "Home" },
    { "SUPER + SHIFT + Right", "SHIFT",      "End" },
    { "SUPER + SHIFT + Up",    "CTRL SHIFT", "Home" },
    { "SUPER + SHIFT + Down",  "CTRL SHIFT", "End" },
    { "ALT + Left",            "CTRL",       "Left" },
    { "ALT + Right",           "CTRL",       "Right" },
    { "ALT + SHIFT + Left",    "CTRL SHIFT", "Left" },
    { "ALT + SHIFT + Right",   "CTRL SHIFT", "Right" },
    { "ALT + BackSpace",       "CTRL",       "BackSpace" },
}) do
    bind(m[1], send_fn(m[2], m[3]), REP)
end

bind("SUPER + BackSpace", function()
    if is_term() then
        send("CTRL", "U")
    elseif active_class() == "com.amirulhisyam.Files" then
        send("", "Delete")
    else
        send("SHIFT", "Home")
        send("", "BackSpace")
    end
end)

-- Window lifecycle, minimize/restore, and cycling.
bind("SUPER + Q", function()
    local cls = active_class()
    if cls == "" then return end
    for _, w in ipairs(hl.get_windows() or {}) do
        if w.class == cls then
            hl.dispatch(hl.dsp.window.close({ window = w }))
        end
    end
end)

local minimize = hl.dsp.window.move({ workspace = "special:minimized", follow = false })
for _, m in ipairs({
    { "SUPER + H",           minimize },
    { "SUPER + M",           minimize },
    { "SUPER + SHIFT + M",   hl.dsp.exec_cmd("sh " .. HOME .. "/.config/hypr/stark/restore-minimized.sh") },
    { "SUPER + Tab",         hl.dsp.window.cycle_next() },
    { "SUPER + SHIFT + Tab", hl.dsp.window.cycle_next() },
    { "SUPER + grave",       hl.dsp.window.cycle_next() },
}) do
    bind(m[1], m[2])
end

-- Screenshots (code:12/13 = physical 3/4 so Shift works).
local shot_dir = 'dir="$HOME/Pictures/Screenshots"; mkdir -p "$dir"; f="$dir/Screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"'
for _, m in ipairs({
    { "SUPER + SHIFT + code:12",        shot_dir .. '; grim "$f" && wl-copy --type image/png < "$f" && "$HOME/.local/bin/shot-preview" "$f"' },
    { "SUPER + SHIFT + code:13",        'g=$(slurp) || exit 0; ' .. shot_dir .. '; grim -g "$g" "$f" && wl-copy --type image/png < "$f" && "$HOME/.local/bin/shot-preview" "$f"' },
    { "CTRL + SUPER + SHIFT + code:12", 'grim - | wl-copy --type image/png' },
    { "CTRL + SUPER + SHIFT + code:13", 'g=$(slurp) || exit 0; grim -g "$g" - | wl-copy --type image/png' },
}) do
    bind(m[1], hl.dsp.exec_cmd(m[2]))
end

-- System, apps, and window state.
for _, m in ipairs({
    { "CTRL + SUPER + F",  hl.dsp.window.fullscreen({ mode = "fullscreen" }) },
    { "CTRL + SUPER + V",  hl.dsp.window.float({ action = "toggle" }) },
    { "CTRL + SUPER + B",  hl.dsp.exec_cmd("firefox") },
    { "CTRL + SUPER + E",  hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/stark-files") },
    { "SUPER + SHIFT + Q", hl.dsp.exit() },
}) do
    bind(m[1], m[2])
end

-- Workspaces and window focus/movement.
for i = 1, 10 do
    local k = tostring(i % 10)
    bind("CTRL + " .. k,         hl.dsp.focus({ workspace = i }))
    bind("CTRL + SHIFT + " .. k, hl.dsp.window.move({ workspace = i }))
end
bind("CTRL + Left",  hl.dsp.focus({ workspace = "e-1" }))
bind("CTRL + Right", hl.dsp.focus({ workspace = "e+1" }))

for _, d in ipairs({ { "Left", "left" }, { "Right", "right" }, { "Up", "up" }, { "Down", "down" } }) do
    bind("CTRL + ALT + " .. d[1],         hl.dsp.focus({ direction = d[2] }))
    bind("CTRL + ALT + SHIFT + " .. d[1], hl.dsp.window.move({ direction = d[2] }))
end

-- The screenshot thumbnail: bottom-right corner, never takes focus.
hl.window_rule({ match = { class = "^shot-preview$" }, float = true, pin = true, no_initial_focus = true,
    move = "(monitor_w-window_w-16) (monitor_h-window_h-16)", ["hyprbars:no_bar"] = true })
