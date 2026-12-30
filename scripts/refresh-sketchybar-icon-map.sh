#!/usr/bin/env bash
# Refresh sketchybar app-font icon map from the upstream release matching the
# installed font cask: mismatched versions can render boxes for ligatures present
# in one but not the other.
# Source: https://github.com/kvndrsslr/sketchybar-app-font
#
# Writes to: sketchybar/.config/sketchybar/icon_map.sh, with the version in a
# header line that scripts/check-icon-map.sh reads.

set -euo pipefail

REPO="kvndrsslr/sketchybar-app-font"
FONT_CASK="font-sketchybar-app-font"

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="$DOTFILES_DIR/sketchybar/.config/sketchybar/icon_map.sh"
TMP="$(mktemp "${TMPDIR:-/tmp}/icon_map.XXXXXX")"
OUT="$(mktemp "${TMPDIR:-/tmp}/icon_map.XXXXXX")"
trap 'rm -f "$TMP" "$OUT"' EXIT

INSTALLED_FONT="$(brew list --cask --versions "$FONT_CASK" | awk '{print $2}')"
# The cask may or may not spell the version with a leading "v"; the tags do.
VERSION="${INSTALLED_FONT#v}"
URL="https://github.com/$REPO/releases/download/v$VERSION/icon_map.sh"
echo "==> fetching icon_map.sh from $REPO"
curl -fsSL --retry 3 -o "$TMP" "$URL"

if ! bash -n "$TMP"; then
  echo "ERROR: downloaded file failed bash -n syntax check" >&2
  exit 1
fi

if ! grep -q '^function __icon_map' "$TMP"; then
  echo "ERROR: downloaded file missing __icon_map function" >&2
  exit 1
fi

# Insert the version header below the shebang.
awk -v header="# sketchybar-app-font version: $VERSION" 'NR == 2 { print header } { print }' "$TMP" >"$OUT"

# mktemp creates 0600; the tracked file is 0644.
chmod 644 "$OUT"
mv "$OUT" "$TARGET"
echo "    wrote $TARGET ($(wc -l <"$TARGET" | tr -d ' ') lines)"
echo "    reload sketchybar with: sketchybar --reload"
