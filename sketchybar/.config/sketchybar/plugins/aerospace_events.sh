#!/usr/bin/env bash
# Bridge AeroSpace events to sketchybar via `aerospace subscribe` (0.21.0+),
# replacing per-event exec callbacks in aerospace.toml with one long-lived
# stream. Launched by aerospace.toml's after-startup-command. A stream that ends
# while the server still answers is reconnected; once the server is gone this
# exits, so an AeroSpace restart leaves exactly one copy.
#
# Stream is JSON lines, e.g. {"_event":"focus-changed","windowId":75,...}.
# Only the event name matters, so match it with `case` instead of parsing JSON.
# focus-changed is also sent on every workspace and monitor switch, so
# focused-workspace-changed would only refresh twice. AeroSpace has no
# window-closed or window-moved event: moving a window, or closing the focused
# one, shows up as a focus change. Closing an unfocused window sends nothing.

while true; do
  aerospace subscribe window-detected focus-changed mode-changed |
    while IFS= read -r line; do
      case "$line" in
      *'"_event":"mode-changed"'*)
        # {"_event":"mode-changed","mode":"service"} — also sent once on connect.
        # A line without a mode reads as main, which hides the pill.
        mode=main
        if [[ "$line" == *'"mode":"'* ]]; then
          mode="${line#*\"mode\":\"}"
          mode="${mode%%\"*}"
        fi
        sketchybar --trigger aerospace_mode_change MODE="$mode"
        ;;
      *'"_event":"window-detected"'* | *'"_event":"focus-changed"'*)
        sketchybar --trigger aerospace_workspace_change
        ;;
      esac
    done
  aerospace list-modes --current >/dev/null 2>&1 || exit 0
  sleep 1
done
