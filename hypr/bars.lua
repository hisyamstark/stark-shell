local so = os.getenv("HOME") .. "/.local/lib/hyprbars.so"
hl.on("hyprland.start", function() hl.exec_cmd("hyprctl plugin load " .. so .. " && hyprctl reload") end)
hl.bind("SUPER + M", hl.dsp.exec_cmd("sh " .. os.getenv("HOME") .. "/.config/hypr/stark/restore-minimized.sh"))
if hl.plugin.hyprbars then
  hl.config({ plugin = { hyprbars = { bar_height = 32, bar_color = "rgba(1c1c1c80)", bar_blur = true, bar_padding = 8, bar_buttons_alignment = "left", bar_button_padding = 8, bar_text_size = 10, bar_text_font = "JetBrains Mono", col = { text = "rgb(c4c4c4)" }, bar_part_of_window = true, bar_precedence_over_border = true } } })
  -- buttons left to right, macOS order: close, minimize, maximize
  hl.plugin.hyprbars.add_button({ bg_color = "rgb(ff2d20)", fg_color = "rgb(000000)", size = 16, icon = "×", action = "hyprctl dispatch 'hl.dsp.window.close()'" })
  hl.plugin.hyprbars.add_button({ bg_color = "rgb(8a8a8a)", fg_color = "rgb(000000)", size = 16, icon = "−", action = [[hyprctl dispatch 'hl.dsp.window.move({ workspace = "special:minimized", follow = false })']] })
  hl.plugin.hyprbars.add_button({ bg_color = "rgb(ff7a00)", fg_color = "rgb(000000)", size = 16, icon = "□", action = [[hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })']] })
  hl.window_rule({ match = { class = "negative:^kitty$" }, opacity = "0.88 0.82" })
end
