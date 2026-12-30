#!/usr/bin/env bash
# Per-monitor front-app indicator with MRU state cache.
# Run by the hidden front_app_controller item on each aerospace_workspace_change
# event (AeroSpace workspace/focus/window changes):
#   1. Refresh cache from globally focused window (monitor, workspace, app).
#   2. Render every front_app.<mon> item from its (monitor, workspace) cache
#      entry, falling back to first window in the workspace if no entry exists or
#      the cached app no longer has a window there.
# <mon> is AeroSpace's %{monitor-appkit-nsscreen-screens-id} (the numbering
# sketchybar's `display=` uses).
#
# Cache lives under $TMPDIR per-user; survives sketchybar reloads, clears on
# reboot. Bash 3.2 compatible.
source "$CONFIG_DIR/icon_map.sh"
source "$CONFIG_DIR/workspaces.sh"

STATE_DIR="${TMPDIR:-/tmp}/sketchybar-front-app-${USER}"
mkdir -p "$STATE_DIR"

# --- 1. Refresh cache from current global focus ---------------------------
FOCUSED=$(aerospace list-windows --focused --format '%{monitor-appkit-nsscreen-screens-id}%{tab}%{workspace}%{tab}%{app-name}' 2>/dev/null)
if [ -n "$FOCUSED" ]; then
  IFS=$'\t' read -r FMON FWS FAPP <<<"$FOCUSED"
  if [ -n "$FMON" ] && [ -n "$FWS" ] && [ -n "$FAPP" ]; then
    # Renamed into place: a concurrent run must never read a half-written entry.
    printf '%s' "$FAPP" >"$STATE_DIR/tmp.$$" &&
      mv -f "$STATE_DIR/tmp.$$" "$STATE_DIR/mon$FMON-ws$FWS"
  fi
fi

# --- 2. Render every monitor ----------------------------------------------
# A failed query keeps the items as they are rather than hiding them.
# `list-workspaces --monitor N` takes AeroSpace's spatial monitor-id, not the
# NSScreen index, so filter the --all listing instead.
VISIBLE=$(aerospace list-workspaces --all --format '%{monitor-appkit-nsscreen-screens-id}%{tab}%{workspace-is-visible}%{tab}%{workspace}' 2>/dev/null) || exit 0
WINDOWS=$(aerospace list-windows --all --format '%{workspace}%{tab}%{app-name}' 2>/dev/null) || exit 0

ARGS=()
for mon in $(seq 1 "$MAX_MONITORS"); do
  VIS=$(awk -F'\t' -v mon="$mon" '$1 == mon && $2 == "true" { print $3; exit }' <<<"$VISIBLE")
  APPS=""
  if [ -n "$VIS" ]; then
    APPS=$(awk -F'\t' -v ws="$VIS" '$1 == ws { print $2 }' <<<"$WINDOWS")
  fi

  APP=""
  CACHE_FILE="$STATE_DIR/mon$mon-ws$VIS"
  if [ -n "$VIS" ] && [ -f "$CACHE_FILE" ]; then
    APP=$(cat "$CACHE_FILE" 2>/dev/null)
  fi

  # Verify cached app still has a window in the visible workspace.
  if [ -n "$APP" ] && ! grep -qFx -- "$APP" <<<"$APPS"; then
    APP=""
    rm -f "$CACHE_FILE"
  fi

  # Fallback: first window in workspace (tree order).
  [ -n "$APP" ] || APP="${APPS%%$'\n'*}"

  if [ -z "$APP" ]; then
    ARGS+=(--set "front_app.$mon" drawing=off)
  else
    __icon_map "$APP"
    ARGS+=(--set "front_app.$mon" drawing=on icon="$icon_result" label="$APP")
  fi
done

sketchybar "${ARGS[@]}"
