-- Stark Dash: always running on its own layer, Ctrl+Cmd+D shows or hides it.
local run = os.getenv("HOME") .. "/.local/share/stark-shell/dashboard/run.sh"

hl.window_rule({
    match = { class = "^stark-dash$" },
    workspace = "special:dash silent",
    opacity = "1 override 1 override",
    ["hyprbars:no_bar"] = true,
    -- stays under the top bar, which carries the logo and clock
    suppress_event = "fullscreen maximize",
    border_size = 0,
})
-- Reopens the window if it was closed and the layer is toggled again.
hl.workspace_rule({ workspace = "special:dash", gaps_in = 0, gaps_out = 0, on_created_empty = run })
hl.bind("CTRL + SUPER + D", hl.dsp.workspace.toggle_special("dash"))
hl.on("hyprland.start", function()
    hl.exec_cmd(run .. " login")
end)
-- An app launched while the dashboard is up belongs on the screen underneath.
hl.on("window.open", function(w)
    if w.class == "stark-dash" or not w.workspace or w.workspace.name ~= "special:dash" then return end
    local under = hl.get_active_workspace()
    hl.dispatch(hl.dsp.window.move({ workspace = under.id, window = w }))
    local shown = hl.get_active_special_workspace()
    if shown and shown.name == "special:dash" then
        hl.dispatch(hl.dsp.workspace.toggle_special("dash"))
    end
end)
