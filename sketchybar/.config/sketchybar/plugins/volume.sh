#!/usr/bin/env bash
# Output volume + mute state. volume_change only carries the level ($INFO), so
# one osascript call reads both; $INFO still wins for the level when present.
source "$CONFIG_DIR/colors.sh"

# "<volume>|<muted>", e.g. "50|false". The volume is "missing value" when the
# output device has no software volume control (some HDMI/DisplayPort sinks).
IFS='|' read -r VOLUME MUTED <<<"$(osascript \
  -e 'set s to get volume settings' \
  -e 'return (output volume of s as text) & "|" & (output muted of s as text)' 2>/dev/null)"

if [ "$SENDER" = "volume_change" ] && [ -n "$INFO" ]; then
  VOLUME="$INFO"
fi

if [ "$MUTED" = "true" ]; then
  sketchybar --set "$NAME" icon="󰖁" icon.color="$OVERLAY0" \
    label.drawing=on label="muted"
  exit 0
fi

case "$VOLUME" in
  100|[6-9][0-9]) ICON="󰕾"; COLOR=$PEACH ;;
  [3-5][0-9])     ICON="󰖀"; COLOR=$PEACH ;;
  [1-9]|[1-2][0-9]) ICON="󰕿"; COLOR=$YELLOW ;;
  0)              ICON="󰖁"; COLOR=$OVERLAY0 ;;
  *)
    # No readable level: keep the icon, drop the "<n>%" label.
    sketchybar --set "$NAME" icon="󰕾" icon.color="$PEACH" label.drawing=off
    exit 0
    ;;
esac

sketchybar --set "$NAME" icon="$ICON" \
                         icon.color="$COLOR" \
                         label.drawing=on \
                         label="${VOLUME}%"
