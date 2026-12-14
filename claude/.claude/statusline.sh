#!/usr/bin/env bash
# Global statusLine command. Reads Claude Code's JSON session data on stdin
# and prints two lines:
#   Line 1: [Model] effort [style] cwd | ⑂worktree branch +staged ~modified ?untracked
#   Line 2: <bar> pct% | tokens_used/window_size | $cost | +added/-removed | Mm Ss | 5h% 7d%
#
# The bar and pct% are tokens_used / window_size, the same measure as the
# token counter. tokens_used is `context_window.total_input_tokens`: the
# current context, not tokens summed over the session.
# `context_window.used_percentage` is deliberately not used: it is measured
# against the auto-compact window, so the two would disagree.
#
# Field paths track the current Claude Code statusLine JSON schema
# (code.claude.com/docs/en/statusline). Git status is cached per session_id
# with a 5s TTL to keep the script fast on event-driven refreshes.

set -uo pipefail

input="$(cat)"

# --- jq extraction (single call, US-separated to keep empty fields stable) --
IFS=$'\x1f' read -r MODEL CWD SESSION_ID IN_TOK CTX_SIZE COST_USD DUR_MS STYLE RL5 RL7 EFFORT WORKTREE LINES_ADD LINES_DEL < <(
  printf '%s' "$input" | jq -r '[
		.model.display_name // "claude",
		.workspace.current_dir // .cwd // "",
		.session_id // "no-session",
		.context_window.total_input_tokens // 0,
		.context_window.context_window_size // 200000,
		.cost.total_cost_usd // 0,
		.cost.total_duration_ms // 0,
		.output_style.name // "",
		(.rate_limits.five_hour.used_percentage // -1),
		(.rate_limits.seven_day.used_percentage // -1),
		.effort.level // "",
		.workspace.git_worktree // "",
		(.cost.total_lines_added // 0),
		(.cost.total_lines_removed // 0)
	] | map(tostring) | join("")' 2>/dev/null
)

# Malformed or empty input leaves fields blank; keep the arithmetic below quiet.
int_or_zero() { case "$1" in '' | *[!0-9]*) echo 0 ;; *) echo "$1" ;; esac; }
IN_TOK=$(int_or_zero "${IN_TOK:-}")
CTX_SIZE=$(int_or_zero "${CTX_SIZE:-}")
DUR_MS=$(int_or_zero "${DUR_MS%.*}")
LINES_ADD=$(int_or_zero "${LINES_ADD:-}")
LINES_DEL=$(int_or_zero "${LINES_DEL:-}")
: "${COST_USD:=0}" "${MODEL:=claude}" "${CWD:=}" "${SESSION_ID:=no-session}" "${RL5:=-1}" "${RL7:=-1}"

DIR="${CWD##*/}"
PCT_INT=0
[ "$CTX_SIZE" -gt 0 ] && PCT_INT=$((IN_TOK * 100 / CTX_SIZE))

# --- Git branch + dirty count (cached per session) -------------------------
CACHE_FILE="${TMPDIR:-/tmp}/claude-statusline-git-${SESSION_ID}"
CACHE_TTL=5
stale=1
if [ -f "$CACHE_FILE" ]; then
  mtime=$(stat -f %m "$CACHE_FILE" 2>/dev/null || stat -c %Y "$CACHE_FILE" 2>/dev/null || echo 0)
  [ $(($(date +%s) - mtime)) -le "$CACHE_TTL" ] && stale=0
fi
if [ "$stale" -eq 1 ]; then
  # One git call. --no-optional-locks: a status refresh must never take
  # index.lock away from a git command running at the same time.
  # porcelain v2: "1/2 XY …" changed (X staged, Y worktree), "u …" unmerged,
  # "? path" untracked; detached HEAD falls back to the short commit id.
  status_line=""
  if [ -n "$CWD" ]; then
    status_line=$(git -C "$CWD" --no-optional-locks status --porcelain=v2 --branch --untracked-files=all 2>/dev/null |
      awk '
        $1 == "#" && $2 == "branch.oid"  { oid = substr($3, 1, 7) }
        $1 == "#" && $2 == "branch.head" { head = $3 }
        $1 == "1" || $1 == "2" {
          if (substr($2, 1, 1) != ".") staged++
          if (substr($2, 2, 1) != ".") modified++
        }
        $1 == "u" { modified++ }
        $1 == "?" { untracked++ }
        END {
          if (head == "") exit
          if (head == "(detached)") head = oid
          printf "%s\037%d\037%d\037%d", head, staged, modified, untracked
        }')
  fi
  [ -n "$status_line" ] || status_line=$'\x1f0\x1f0\x1f0'
  # Write then rename: Claude Code cancels an in-flight run when a new update
  # arrives, which must not leave a truncated cache behind. Best-effort: an
  # unwritable cache dir only costs a recompute on the next run.
  tmp_cache="${CACHE_FILE}.$$"
  { printf '%s\n' "$status_line" >"$tmp_cache" && mv -f "$tmp_cache" "$CACHE_FILE"; } 2>/dev/null ||
    rm -f "$tmp_cache" 2>/dev/null
else
  status_line=$(<"$CACHE_FILE")
fi
IFS=$'\x1f' read -r BRANCH STAGED MODIFIED UNTRACKED < <(printf '%s\n' "$status_line")
: "${BRANCH:=}" "${STAGED:=0}" "${MODIFIED:=0}" "${UNTRACKED:=0}"

# --- Colors + thresholds ---------------------------------------------------
CYAN=$'\033[36m'
GREEN=$'\033[32m'
YELLOW=$'\033[33m'
RED=$'\033[31m'
DIM=$'\033[2m'
RESET=$'\033[0m'

if [ "$PCT_INT" -ge 90 ]; then
  BAR_COLOR="$RED"
elif [ "$PCT_INT" -ge 70 ]; then
  BAR_COLOR="$YELLOW"
else
  BAR_COLOR="$GREEN"
fi

# --- Progress bar ----------------------------------------------------------
BAR_WIDTH=10
FILLED=$((PCT_INT * BAR_WIDTH / 100))
[ "$FILLED" -gt "$BAR_WIDTH" ] && FILLED="$BAR_WIDTH"
EMPTY=$((BAR_WIDTH - FILLED))
BAR=""
[ "$FILLED" -gt 0 ] && printf -v FILL "%${FILLED}s" && BAR="${FILL// /█}"
[ "$EMPTY" -gt 0 ] && printf -v PAD "%${EMPTY}s" && BAR="${BAR}${PAD// /░}"

# --- Humanize token counts -------------------------------------------------
human() {
  local n="$1"
  if [ "$n" -ge 1000000 ]; then
    awk -v n="$n" 'BEGIN { printf("%.1fM", n/1000000) }'
  elif [ "$n" -ge 10000 ]; then
    awk -v n="$n" 'BEGIN { printf("%dK", n/1000) }'
  elif [ "$n" -ge 1000 ]; then
    awk -v n="$n" 'BEGIN { printf("%.1fK", n/1000) }'
  else
    printf '%d' "$n"
  fi
}
TOK_USED=$(human "$IN_TOK")
TOK_MAX=$(human "$CTX_SIZE")

# --- Cost + duration -------------------------------------------------------
COST_FMT=$(printf '$%.2f' "$COST_USD")
DUR_SEC=$((DUR_MS / 1000))
MINS=$((DUR_SEC / 60))
SECS=$((DUR_SEC % 60))

# --- Git segment for line 1 ------------------------------------------------
GIT_SEG=""
if [ -n "$BRANCH" ]; then
  [ "${#BRANCH}" -gt 20 ] && BRANCH="${BRANCH:0:19}…"
  GIT_SEG=" ${DIM}|${RESET}"
  # Worktree marker — present only for linked git worktrees.
  [ -n "$WORKTREE" ] && GIT_SEG="${GIT_SEG} ${DIM}⑂${RESET}"
  GIT_SEG="${GIT_SEG} ${YELLOW}${BRANCH}${RESET}"
  [ "$STAGED" -gt 0 ] && GIT_SEG="${GIT_SEG} ${GREEN}+${STAGED}${RESET}"
  [ "$MODIFIED" -gt 0 ] && GIT_SEG="${GIT_SEG} ${YELLOW}~${MODIFIED}${RESET}"
  [ "$UNTRACKED" -gt 0 ] && GIT_SEG="${GIT_SEG} ${DIM}?${UNTRACKED}${RESET}"
fi

# --- Output style badge (hide when absent or "default") --------------------
STYLE_BADGE=""
if [ -n "$STYLE" ] && [ "$STYLE" != "default" ]; then
  STYLE_BADGE="${DIM}[${STYLE}]${RESET}"
fi

# --- Reasoning effort badge (absent when model has no effort control) -------
EFFORT_BADGE=""
[ -n "$EFFORT" ] && EFFORT_BADGE=" ${DIM}${EFFORT}${RESET}"

# --- Code churn segment (hide when nothing added/removed) ------------------
CHURN_SEG=""
if [ "$LINES_ADD" -gt 0 ] || [ "$LINES_DEL" -gt 0 ]; then
  CHURN_SEG=" ${DIM}|${RESET} ${GREEN}+${LINES_ADD}${RESET}${DIM}/${RESET}${RED}-${LINES_DEL}${RESET}"
fi

# --- Rate limits segment (absent for non-subscribers) ----------------------
RL5_INT="${RL5%.*}"
RL7_INT="${RL7%.*}"
[ -z "$RL5_INT" ] && RL5_INT=-1
[ -z "$RL7_INT" ] && RL7_INT=-1
rl_color() {
  if [ "$1" -ge 90 ]; then
    printf '%s' "$RED"
  elif [ "$1" -ge 70 ]; then
    printf '%s' "$YELLOW"
  else
    printf '%s' "$GREEN"
  fi
}
RL_SEG=""
if [ "$RL5_INT" -ge 0 ] || [ "$RL7_INT" -ge 0 ]; then
  RL_SEG=" ${DIM}|${RESET}"
  [ "$RL5_INT" -ge 0 ] && RL_SEG="${RL_SEG} $(rl_color "$RL5_INT")5h:${RL5_INT}%${RESET}"
  [ "$RL7_INT" -ge 0 ] && RL_SEG="${RL_SEG} $(rl_color "$RL7_INT")7d:${RL7_INT}%${RESET}"
fi

# --- Output ---------------------------------------------------------------
printf '%s[%s]%s%s%s %s%s\n' "$CYAN" "$MODEL" "$RESET" "$EFFORT_BADGE" "$STYLE_BADGE" "$DIR" "$GIT_SEG"
LINE2="${BAR_COLOR}${BAR}${RESET} ${PCT_INT}%"
LINE2="${LINE2} ${DIM}|${RESET} ${TOK_USED}/${TOK_MAX}"
LINE2="${LINE2} ${DIM}|${RESET} ${COST_FMT}"
LINE2="${LINE2}${CHURN_SEG}"
LINE2="${LINE2} ${DIM}|${RESET} ${MINS}m ${SECS}s"
LINE2="${LINE2}${RL_SEG}"
printf '%s\n' "$LINE2"
