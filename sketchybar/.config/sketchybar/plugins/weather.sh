#!/usr/bin/env bash
# Fetch current temperature, condition, sunrise and sunset from wttr.in, for the
# city in weather.local (one line, untracked) or else the auto-IP location. Cache
# last good result so an offline poll keeps the previous reading for an hour.

source "$CONFIG_DIR/colors.sh"

CACHE="${TMPDIR:-/tmp}/sketchybar-weather-${USER}"

CITY=
# `read` fails on a last line without a newline but still fills CITY.
[ -r "$CONFIG_DIR/weather.local" ] && IFS= read -r CITY <"$CONFIG_DIR/weather.local"
# Retries cover the network still coming up after wake. Worst case is about 31s,
# under sketchybar's 60s script limit.
DATA="$(curl -fsS --max-time 4 --retry 3 --retry-delay 5 --retry-all-errors "https://wttr.in/${CITY// /+}?format=%t|%C|%S|%s" 2>/dev/null)"

if [ -n "$DATA" ] && [[ "$DATA" == *"|"* ]]; then
  printf '%s\n%s\n' "$CITY" "$DATA" >"$CACHE"
else
  DATA=
  # The cache's first line is its city, so another city's reading is never shown.
  if [ -n "$(find "$CACHE" -mmin -60 2>/dev/null)" ]; then
    {
      IFS= read -r CACHED_CITY
      IFS= read -r CACHED_DATA
    } <"$CACHE"
    [ "$CACHED_CITY" = "$CITY" ] && DATA="$CACHED_DATA"
  fi
fi

if [ -z "$DATA" ]; then
  sketchybar --set "$NAME" icon="󰖐" icon.color=$OVERLAY0 label="--"
  exit 0
fi

IFS='|' read -r TEMP COND SUNRISE SUNSET <<<"$DATA"
TEMP="${TEMP## }"
TEMP="${TEMP%% }"
TEMP="${TEMP#+}"

# wttr.in capitalises only the first word ("Patchy rain nearby"), so match
# lower-cased. Most specific first: "Light rain, mist" must read as rain.
COND="$(printf '%s' "$COND" | tr '[:upper:]' '[:lower:]')"

# Sunrise/sunset are in the location's local time, taken to be ours: a city in
# another time zone gets the day and night icons at the wrong hours.
NOW="$(date +%H:%M:%S)"
NIGHT=
if [ -n "$SUNRISE" ] && [ -n "$SUNSET" ] && { [[ "$NOW" < "$SUNRISE" ]] || [[ "$NOW" > "$SUNSET" ]]; }; then
  NIGHT=1
fi

case "$COND" in
*thunder*)
  ICON="󰖓"
  COLOR=$MAUVE
  ;;
*snow* | *blizzard* | *sleet* | *ice*)
  ICON="󰼶"
  COLOR=$SKY
  ;;
*rain* | *drizzle* | *shower*)
  ICON="󰖖"
  COLOR=$BLUE
  ;;
*mist* | *fog* | *haze*)
  ICON="󰖑"
  COLOR=$OVERLAY1
  ;;
*partly*)
  ICON="󰖕"
  COLOR=$SUBTEXT0
  ;;
*cloudy* | *overcast*)
  ICON="󰖐"
  COLOR=$OVERLAY2
  ;;
*)
  if [ -n "$NIGHT" ]; then
    ICON="󰖔"
    COLOR=$LAVENDER
  else
    ICON="󰖙"
    COLOR=$YELLOW
  fi
  ;;
esac

sketchybar --set "$NAME" icon="$ICON" icon.color="$COLOR" label="$TEMP"
