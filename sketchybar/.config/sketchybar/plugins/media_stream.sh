#!/usr/bin/env bash
# Bridge `media-control stream` to sketchybar, replacing a 25s `get` poll
# (macOS 26 deprecated the built-in media_change event). Writes the current
# title/artist to a cache file, then fires media_update; plugins/media.sh
# renders from that cache, so a sketchybar reload repaints without a new query.
#
# Started by sketchybarrc on every load. The newest copy wins: it stops the one
# named in the pidfile, so a reload picks up changes to this script and restarts a
# stuck stream. As a child of the brew service it stops with sketchybar.

STATE="${TMPDIR:-/tmp}/sketchybar-media-${USER}"
PIDFILE="${TMPDIR:-/tmp}/sketchybar-media-stream-${USER}.pid"
US=$'\x1f' # ASCII unit separator: not IFS whitespace, so empty fields survive

# The parent goes first so it can't respawn a child. Children are listed before
# that, because they are reparented once it dies.
stop_tree() {
  local child children
  children="$(pgrep -P "$1")"
  kill "$1" 2>/dev/null
  for child in $children; do
    stop_tree "$child"
  done
}

if [ -r "$PIDFILE" ]; then
  OLD="$(cat "$PIDFILE" 2>/dev/null)"
  if [ -n "$OLD" ] && ps -p "$OLD" -o command= 2>/dev/null | grep -q 'media_stream\.sh'; then
    stop_tree "$OLD"
  fi
fi
printf '%s' "$$" >"$PIDFILE"

publish() {
  printf '%s%s%s\n' "$1" "$US" "$2" >"$STATE.tmp" && mv -f "$STATE.tmp" "$STATE"
  sketchybar --trigger media_update
}

# --no-diff: every line carries the full payload ({} when nothing is playing).
# Newlines become spaces: `read` below takes one line per update.
# The outer loop restarts the stream if media-control's perl adapter dies.
while true; do
  media-control stream --no-diff --no-artwork 2>/dev/null |
    jq --unbuffered -r 'def line: . // "" | gsub("[\r\n]+"; " ");
      .payload | "\(.title | line)\u001f\(.artist | line)"' 2>/dev/null |
    while IFS="$US" read -r TITLE ARTIST; do
      # Most updates are about something the bar doesn't show, like position.
      [ "$TITLE$US$ARTIST" = "$LAST" ] && continue
      LAST="$TITLE$US$ARTIST"
      publish "$TITLE" "$ARTIST"
    done
  # Stream ended: clear rather than leave a stale title showing.
  publish "" ""
  sleep 5
done
