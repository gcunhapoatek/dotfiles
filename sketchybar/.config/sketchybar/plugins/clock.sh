#!/usr/bin/env bash
# $NAME is the time item; the date item to its left has no script of its own.
sketchybar --set "$NAME" label="$(date '+%H:%M')" \
  --set date label="$(date '+%a %d %b')"
