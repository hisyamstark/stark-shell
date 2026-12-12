#!/bin/sh
ws=$(hyprctl activeworkspace -j | jq .id)
w=$(hyprctl clients -j | jq -r '[.[]|select(.workspace.name=="special:minimized")]|sort_by(.focusHistoryID)|.[0].address // empty')
[ -n "$w" ] && hyprctl dispatch "hl.dsp.window.move({ workspace = $ws, window = \"address:$w\" })"
