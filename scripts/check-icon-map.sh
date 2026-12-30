#!/usr/bin/env bash
# Fail when icon_map.sh was generated for another version of the app font than
# the installed cask. Fix with `make sketchybar-icon-map`.

set -euo pipefail

FONT_CASK="font-sketchybar-app-font"
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAP="$DOTFILES_DIR/sketchybar/.config/sketchybar/icon_map.sh"

MAP_VERSION="$(sed -n 's/^# sketchybar-app-font version: //p' "$MAP")"
INSTALLED_FONT="$(brew list --cask --versions "$FONT_CASK" | awk '{print $2}')"

if [ "$MAP_VERSION" != "${INSTALLED_FONT#v}" ]; then
  echo "icon map is for ${MAP_VERSION:-an unknown version}, installed $FONT_CASK is $INSTALLED_FONT" >&2
  exit 1
fi
