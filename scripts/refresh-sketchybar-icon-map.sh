#!/usr/bin/env bash
# Refresh sketchybar app-font icon map from the latest upstream release.
# Source: https://github.com/kvndrsslr/sketchybar-app-font
#
# Writes to: sketchybar/.config/sketchybar/icon_map.sh
# Warns if the installed font cask version differs from the fetched map version
# (mismatched releases can render boxes for ligatures present in one but not the other).

set -euo pipefail

REPO="kvndrsslr/sketchybar-app-font"
FONT_CASK="font-sketchybar-app-font"

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="$DOTFILES_DIR/sketchybar/.config/sketchybar/icon_map.sh"
TMP="$(mktemp "${TMPDIR:-/tmp}/icon_map.XXXXXX")"
trap 'rm -f "$TMP"' EXIT

# Resolve the tag first and download that release's asset, so the map we write
# is the one we report. Without gh, fall back to `latest` (tag unknown).
LATEST_TAG=""
if command -v gh >/dev/null 2>&1; then
  LATEST_TAG="$(gh release view --repo "$REPO" --json tagName --jq .tagName 2>/dev/null || true)"
fi
echo "    upstream release: ${LATEST_TAG:-unknown}"

if [ -n "$LATEST_TAG" ]; then
  URL="https://github.com/$REPO/releases/download/$LATEST_TAG/icon_map.sh"
else
  URL="https://github.com/$REPO/releases/latest/download/icon_map.sh"
fi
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

INSTALLED_FONT="$(brew list --cask --versions "$FONT_CASK" 2>/dev/null | awk '{print $2}' || true)"
# Compare without a leading "v": the cask and the tag may spell it either way.
if [ -n "$INSTALLED_FONT" ] && [ -n "$LATEST_TAG" ] && [ "${INSTALLED_FONT#v}" != "${LATEST_TAG#v}" ]; then
  echo "WARNING: installed $FONT_CASK is $INSTALLED_FONT, map is $LATEST_TAG."
  echo "         Run: brew upgrade --cask $FONT_CASK   (to keep font and map in sync)"
fi

# mktemp creates 0600; the tracked file is 0644.
chmod 644 "$TMP"
mv "$TMP" "$TARGET"
trap - EXIT
echo "    wrote $TARGET ($(wc -l <"$TARGET" | tr -d ' ') lines)"
echo "    reload sketchybar with: sketchybar --reload"
