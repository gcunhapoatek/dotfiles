#!/usr/bin/env bash
# Global statusLine command. Reads Claude Code's JSON session data on stdin
# and prints two lines:
#   Line 1: [Model] effort fast [style] cwd | ⑂worktree branch ⇡ahead ⇣behind +staged ~modified ?untracked #PR state
#   Line 2: <bar> pct% | tokens_used/window_size | $cost | +added/-removed | Mm Ss or HhMm | cache | miss: cause | 5h% ⇡pace ↻reset 7d% ⇡pace ↻reset
# Pace is how many points the used % is ahead of the time passed in the window.
# The #PR number links to the pull request.
# On a narrow terminal, line 1 drops badges and ahead/behind and shortens the
# directory, and line 2 drops segments to keep the bar and rate limits.
#
# Needs bash 3.2+, jq and git 2.45+ (or 2.39.4, 2.43.4, 2.44.1): older git
# ignores GIT_NO_LAZY_FETCH, so a partial clone's config could run a command.
# STATUSLINE_NERD_FONT=1 swaps some words and separators for icons, which needs
# a Nerd Font in the terminal.
#
# The bar and pct% are tokens_used / window_size, the same measure as the
# token counter. tokens_used is `context_window.total_input_tokens`: the
# current context, not tokens summed over the session.
# The bar colour alone follows `context_window.used_percentage`, which since
# Claude Code 2.1.336 is measured against the auto-compact window: it says how
# close compaction is.
#
# Field paths track the current Claude Code statusLine JSON schema
# (code.claude.com/docs/en/statusline). Git status is cached per session_id
# and cwd with a 5s TTL to keep the script fast on event-driven refreshes.

set -uo pipefail

# Without jq every field would read as a plausible zero, so say what is wrong.
command -v jq >/dev/null 2>&1 || {
  echo 'statusline: jq not found'
  exit 0
}

input="$(cat)"

# --- jq extraction (single call, US-separated to keep empty fields stable) --
# Control characters are flattened so a value cannot cut the record short, shift
# fields or send escapes to the terminal. Windows jq writes CRLF, hence the tr.
IFS=$'\x1f' read -r MODEL CWD SESSION_ID IN_TOK CTX_SIZE COST_USD DUR_MS STYLE RL5 RL7 EFFORT WORKTREE LINES_ADD LINES_DEL RL5_AT RL7_AT CACHE_SEEN CACHE_WARM CACHE_EXPIRES PR_NUM PR_STATE PR_KIND COMPACT_PCT FAST_MODE RECACHE_TOK MISS_AT MISS_CAUSE PR_URL < <(
  printf '%s' "$input" | jq -r '
    def int: if type == "number" then floor else . end;
    [
      .model.display_name // "claude",
      .workspace.current_dir // .cwd // "",
      .session_id // "no-session",
      (.context_window.total_input_tokens // 0 | int),
      (.context_window.context_window_size // 200000 | int),
      .cost.total_cost_usd // 0,
      (.cost.total_duration_ms // 0 | int),
      .output_style.name // "",
      (.rate_limits.five_hour.used_percentage // -1 | int),
      (.rate_limits.seven_day.used_percentage // -1 | int),
      .effort.level // "",
      .workspace.git_worktree // "",
      (.cost.total_lines_added // 0 | int),
      (.cost.total_lines_removed // 0 | int),
      (.rate_limits.five_hour.resets_at // 0 | int),
      (.rate_limits.seven_day.resets_at // 0 | int),
      (.prompt_cache.caching_observed == true),
      (.prompt_cache.warm == true),
      (.prompt_cache.expires_at // 0 | int),
      .pr.number // "",
      .pr.review_state // "",
      .pr.kind // "",
      (.context_window.used_percentage // "" | int),
      (.fast_mode == true),
      (.prompt_cache.recache_tokens_if_cold // 0 | int),
      (.prompt_cache.last_miss_at // 0 | int),
      ([.prompt_cache.last_miss_cause.causes? | arrays | .[] | strings | select(. != "unknown")]
        | if length > 1 then "\(.[0]) +\(length - 1)" else .[0] // "" end),
      .pr.url // ""
    ]| map(tostring | gsub("[[:cntrl:]]"; " ")) | join("\u001f")' 2>/dev/null | tr -d '\r'
)

# Malformed or empty input leaves fields blank; keep the arithmetic below quiet.
int_or() { case "$2" in '' | *[!0-9]*) echo "$1" ;; *) echo "$2" ;; esac; }
IN_TOK=$(int_or 0 "${IN_TOK:-}")
CTX_SIZE=$(int_or 0 "${CTX_SIZE:-}")
DUR_MS=$(int_or 0 "${DUR_MS:-}")
LINES_ADD=$(int_or 0 "${LINES_ADD:-}")
LINES_DEL=$(int_or 0 "${LINES_DEL:-}")
RL5=$(int_or -1 "${RL5:-}")
RL7=$(int_or -1 "${RL7:-}")
RL5_AT=$(int_or 0 "${RL5_AT:-}")
RL7_AT=$(int_or 0 "${RL7_AT:-}")
CACHE_EXPIRES=$(int_or 0 "${CACHE_EXPIRES:-}")
RECACHE_TOK=$(int_or 0 "${RECACHE_TOK:-}")
MISS_AT=$(int_or 0 "${MISS_AT:-}")
: "${COST_USD:=0}" "${MODEL:=claude}" "${CWD:=}"
# session_id becomes part of a path: accept only the characters ids are made of.
[[ "${SESSION_ID:-}" =~ ^[A-Za-z0-9_-]+$ ]] || SESSION_ID=no-session

# A Windows path has no "/" to split on. "/" and "C:\" keep the whole path.
case "$CWD" in
  [A-Za-z]:\\*) DIR="${CWD##*\\}" ;;
  *) DIR="${CWD##*/}" ;;
esac
[ -n "$DIR" ] || DIR="$CWD"
PCT_INT=0
[ "$CTX_SIZE" -gt 0 ] && PCT_INT=$((IN_TOK * 100 / CTX_SIZE))
COMPACT_PCT=$(int_or "$PCT_INT" "${COMPACT_PCT:-}")
NOW=$(date +%s)

# --- Git branch + dirty count (cached per session) -------------------------
CACHE_FILE="${TMPDIR:-/tmp}/claude-statusline-git-${SESSION_ID}"
CACHE_TTL=5
stale=1
cached_cwd=""
status_line=""
# The /tmp fallback is shared: trust only a real file of our own.
if [ -f "$CACHE_FILE" ] && [ -O "$CACHE_FILE" ] && [ ! -L "$CACHE_FILE" ]; then
  # GNU form first: GNU `stat -f` means "file system" and prints to stdout
  # before failing, while BSD `stat -c` fails without output.
  mtime=$(stat -c %Y "$CACHE_FILE" 2>/dev/null || stat -f %m "$CACHE_FILE" 2>/dev/null || echo 0)
  if [ $((NOW - mtime)) -le "$CACHE_TTL" ]; then
    { IFS= read -r cached_cwd && IFS= read -r status_line; } <"$CACHE_FILE"
    [ "$cached_cwd" = "$CWD" ] && stale=0
  fi
fi
# Rendering must not run code from an untrusted repository. git has no switch
# to disable every clean filter, so `git status` is skipped when the repo's own
# config defines one (or when that cannot be ruled out).
has_repo_filter() {
  local found rc=0
  found=$(git -C "$1" config --show-scope --get-regexp '^filter\..*\.(clean|process)$' 2>/dev/null) || rc=$?
  [ "$rc" -le 1 ] || return 0
  case $'\n'"$found" in
    *$'\nlocal\t'* | *$'\nworktree\t'*) return 0 ;;
  esac
  return 1
}

# branch_only and full_status print "branch, staged, modified, untracked,
# unchecked", US-separated, or nothing outside a repository. full_status adds
# "ahead, behind".
branch_only() {
  local head
  head=$(git -C "$1" symbolic-ref --short -q HEAD 2>/dev/null ||
    GIT_NO_LAZY_FETCH=1 git -C "$1" rev-parse --short HEAD 2>/dev/null) || return 0
  printf '%s\037%d\037%d\037%d\037%d' "$head" 0 0 0 1
}

# --no-optional-locks: a status refresh must never take index.lock away from a
# git command running at the same time. A submodule has its own config, so git
# must not run a status inside it.
# porcelain v2: "1/2 XY …" changed (X staged, Y worktree), "u …" unmerged,
# "? path" untracked; detached HEAD falls back to the short commit id.
full_status() {
  GIT_NO_LAZY_FETCH=1 git -C "$1" -c core.fsmonitor=false --no-optional-locks status \
    --porcelain=v2 --branch --untracked-files=normal --ignore-submodules=dirty 2>/dev/null |
    awk '
      $1 == "#" && $2 == "branch.oid"  { oid = substr($3, 1, 7) }
      $1 == "#" && $2 == "branch.head" { head = $3 }
      # "+2 -1", absent without an upstream.
      $1 == "#" && $2 == "branch.ab"   { ahead = substr($3, 2); behind = substr($4, 2) }
      $1 == "1" || $1 == "2" {
        if (substr($2, 1, 1) != ".") staged++
        if (substr($2, 2, 1) != ".") modified++
      }
      $1 == "u" { modified++ }
      $1 == "?" { untracked++ }
      END {
        if (head == "") exit
        if (head == "(detached)") head = oid
        printf "%s\037%d\037%d\037%d\0370\037%d\037%d", head, staged, modified, untracked, ahead, behind
      }'
}

if [ "$stale" -eq 1 ]; then
  status_line=""
  if [ -n "$CWD" ]; then
    if has_repo_filter "$CWD"; then
      status_line=$(branch_only "$CWD")
    else
      status_line=$(full_status "$CWD")
    fi
  fi
  [ -n "$status_line" ] || status_line=$'\x1f0\x1f0\x1f0\x1f0'
  # Write then rename: Claude Code cancels an in-flight run when a new update
  # arrives, which must not leave a truncated cache behind. Best-effort: an
  # unwritable cache dir only costs a recompute on the next run.
  # mktemp, so nobody can plant a symlink at the name before we write to it.
  if tmp_cache=$(mktemp "${CACHE_FILE}.XXXXXX" 2>/dev/null); then
    { printf '%s\n' "$CWD" "$status_line" >"$tmp_cache" && mv -f "$tmp_cache" "$CACHE_FILE"; } 2>/dev/null ||
      rm -f "$tmp_cache" 2>/dev/null
  fi
fi
IFS=$'\x1f' read -r BRANCH STAGED MODIFIED UNTRACKED UNCHECKED AHEAD BEHIND < <(printf '%s\n' "$status_line")
: "${BRANCH:=}" "${STAGED:=0}" "${MODIFIED:=0}" "${UNTRACKED:=0}" "${UNCHECKED:=0}"
: "${AHEAD:=0}" "${BEHIND:=0}"

# --- Colors + thresholds ---------------------------------------------------
CYAN=$'\033[36m'
GREEN=$'\033[32m'
YELLOW=$'\033[33m'
RED=$'\033[31m'
DIM=$'\033[2m'
RESET=$'\033[0m'

if [ "$COMPACT_PCT" -ge 90 ]; then
  BAR_COLOR="$RED"
elif [ "$COMPACT_PCT" -ge 70 ]; then
  BAR_COLOR="$YELLOW"
else
  BAR_COLOR="$GREEN"
fi

# --- Icons -----------------------------------------------------------------
BRANCH_MARK='|'
TREE_MARK='| ⑂'
FAST_MARK=fast
CACHE_MARK=cache
COLD_MARK='cache cold'
# The icons in use, for fits() to count.
ICONS=''
if [ "${STATUSLINE_NERD_FONT:-}" = "1" ]; then
  # Bytes, because bash 3.2 has no \u escapes.
  BRANCH_MARK=$'\xef\x90\x98'
  TREE_MARK=$'\xef\x86\xbb'
  FAST_MARK=$'\xef\x83\xa7'
  CACHE_MARK=$'\xf3\xb0\x86\xbc'
  COLD_MARK=$'\xef\x8b\x9c'
  ICONS="$BRANCH_MARK $TREE_MARK $FAST_MARK $CACHE_MARK $COLD_MARK"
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
    LC_ALL=C awk -v n="$n" 'BEGIN { printf("%.1fM", n/1000000) }'
  elif [ "$n" -ge 10000 ]; then
    LC_ALL=C awk -v n="$n" 'BEGIN { printf("%dK", n/1000) }'
  elif [ "$n" -ge 1000 ]; then
    LC_ALL=C awk -v n="$n" 'BEGIN { printf("%.1fK", n/1000) }'
  else
    printf '%d' "$n"
  fi
}
TOK_USED=$(human "$IN_TOK")
TOK_MAX=$(human "$CTX_SIZE")

# --- Cost + duration -------------------------------------------------------
# LC_ALL=C: comma-decimal locales reject "1.23" and print $0,00.
COST_FMT=$(
  LC_ALL=C
  printf '$%.2f' "$COST_USD"
)
DUR_SEC=$((DUR_MS / 1000))
MINS=$((DUR_SEC / 60))
SECS=$((DUR_SEC % 60))

# Terminal columns of a code point: 2 for East Asian wide characters and emoji,
# else 1. jq has no hex literals.
JQ_COLUMNS='def columns:
  if (. >= 4352 and . <= 4447) or (. >= 9728 and . <= 10175) or
     (. >= 8986 and . <= 8987) or (. >= 9193 and . <= 9196) or
     . == 9200 or . == 9203 or (. >= 9725 and . <= 9726) or
     (. >= 11035 and . <= 11036) or . == 11088 or . == 11093 or
     (. >= 11904 and . <= 42191) or (. >= 44032 and . <= 55203) or
     (. >= 63744 and . <= 64255) or (. >= 65072 and . <= 65103) or
     (. >= 65280 and . <= 65376) or (. >= 65504 and . <= 65510) or
     (. >= 127744 and . <= 128767) or (. >= 129280 and . <= 129791) or
     (. >= 131072 and . <= 262141)
  then 2 else 1 end;'

# display_width STRING: leaves its width in terminal columns in WIDTH.
display_width() {
  local LC_ALL=C
  case "$1" in
    # jq reads UTF-8 in any locale; bash counts bytes under LANG=C.
    *[!\ -~]*) WIDTH=$(jq -rn --arg s "$1" "$JQ_COLUMNS"'$s | explode | map(columns) | add' | tr -d '\r') ;;
    *) WIDTH=${#1} ;;
  esac
}

# truncate STRING MAX: at most MAX columns, ending in "…" when cut.
truncate() {
  display_width "$1"
  if [ "$WIDTH" -le "$2" ]; then
    printf '%s' "$1"
    return
  fi
  jq -rn --arg s "$1" --argjson max "$2" "$JQ_COLUMNS"'
    ($s | explode) as $points
    | [foreach $points[] as $point (0; . + ($point | columns))]
    | map(select(. <= $max - 1)) | length as $kept
    | ($points[0:$kept] | implode) + "…"' | tr -d '\r'
}

# printable STRING: without the C1 controls and bidi overrides that a branch or
# directory name can carry to the terminal. Other format characters stay, as
# emoji need their joiners.
printable() {
  local LC_ALL=C
  case "$1" in
    *[!\ -~]*) jq -rn --arg s "$1" '$s | gsub("[\\p{Cc}\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]"; "")' | tr -d '\r' ;;
    *) printf '%s' "$1" ;;
  esac
}
DIR=$(printable "$DIR")

# --- Git segment for line 1 ------------------------------------------------
GIT_MARK=""
SYNC_SEG=""
COUNT_SEG=""
if [ -n "$BRANCH" ]; then
  BRANCH=$(truncate "$(printable "$BRANCH")" 20)
  # The tree marks a linked git worktree.
  GIT_MARK="$BRANCH_MARK"
  [ -n "$WORKTREE" ] && GIT_MARK="$TREE_MARK"
  [ "$AHEAD" -gt 0 ] && SYNC_SEG=" ${DIM}⇡${AHEAD}${RESET}"
  [ "$BEHIND" -gt 0 ] && SYNC_SEG="${SYNC_SEG} ${DIM}⇣${BEHIND}${RESET}"
  [ "$STAGED" -gt 0 ] && COUNT_SEG=" ${GREEN}+${STAGED}${RESET}"
  [ "$MODIFIED" -gt 0 ] && COUNT_SEG="${COUNT_SEG} ${YELLOW}~${MODIFIED}${RESET}"
  [ "$UNTRACKED" -gt 0 ] && COUNT_SEG="${COUNT_SEG} ${DIM}?${UNTRACKED}${RESET}"
  [ "$UNCHECKED" -eq 1 ] && COUNT_SEG="${COUNT_SEG} ${DIM}unchecked${RESET}"
fi

# Open pull request, or GitLab merge request, for the branch.
PR_SEG=""
PR_LABEL=""
LINK_OPEN=""
LINK_CLOSE=""
if [ -n "$BRANCH" ] && [ -n "${PR_NUM:-}" ]; then
  PR_MARK="#"
  [ "${PR_KIND:-}" = "mr" ] && PR_MARK="!"
  case "${PR_STATE:-}" in
    approved) PR_COLOR="$GREEN" PR_LABEL=" approved" ;;
    changes_requested) PR_COLOR="$RED" PR_LABEL=" changes" ;;
    pending) PR_COLOR="$YELLOW" PR_LABEL=" pending" ;;
    draft) PR_COLOR="$DIM" PR_LABEL=" draft" ;;
    *) PR_COLOR="$DIM" PR_LABEL="" ;;
  esac
  # OSC 8 hyperlink. The jq step turned control characters into spaces, so
  # refusing spaces also refuses a URL that could end the sequence early.
  if [[ "${PR_URL:-}" =~ ^https://[^[:space:]]+$ ]]; then
    LINK_OPEN=$'\033]8;;'"${PR_URL}"$'\a'
    LINK_CLOSE=$'\033]8;;\a'
  fi
  PR_SEG=" ${PR_COLOR}${LINK_OPEN}${PR_MARK}${PR_NUM}${LINK_CLOSE}"
fi

# --- Output style badge (hide when absent or "default") --------------------
STYLE_BADGE=""
if [ -n "$STYLE" ] && [ "$STYLE" != "default" ]; then
  STYLE_BADGE=" ${DIM}[${STYLE}]${RESET}"
fi

# --- Reasoning effort badge (absent when model has no effort control) -------
EFFORT_BADGE=""
[ -n "$EFFORT" ] && EFFORT_BADGE=" ${DIM}${EFFORT}${RESET}"

# --- Fast mode badge -------------------------------------------------------
FAST_BADGE=""
[ "${FAST_MODE:-}" = "true" ] && FAST_BADGE=" ${YELLOW}${FAST_MARK}${RESET}"

# --- Fit to the terminal ---------------------------------------------------
# Claude Code sets COLUMNS. It asks for 4 spare columns plus twice the
# statusLine "padding"; 6 covers a padding of 0 or 1.
COLS=$(int_or 0 "${COLUMNS:-}")
# fits LINE: true when LINE fits; leaves its visible width in WIDTH.
fits() {
  local plain="$1" code glyph
  for code in "$CYAN" "$GREEN" "$YELLOW" "$RED" "$DIM" "$RESET" "$LINK_OPEN" "$LINK_CLOSE"; do
    plain="${plain//"$code"/}"
  done
  # One byte per glyph, so the count also holds under LANG=C.
  for glyph in █ ░ ↻ ⑂ … ⇡ ⇣ $ICONS; do
    plain="${plain//"$glyph"/x}"
  done
  display_width "$plain"
  [ "$COLS" -eq 0 ] || [ "$WIDTH" -le $((COLS - 6)) ]
}

# --- Line 1 ----------------------------------------------------------------
compose_line1() {
  local git="" pr=""
  [ -z "$BRANCH" ] || git=" ${DIM}${GIT_MARK}${RESET} ${YELLOW}${BRANCH}${RESET}"
  [ -z "$PR_SEG" ] || pr="${PR_SEG}${PR_LABEL}${RESET}"
  LINE1="${CYAN}[${MODEL}]${RESET}${EFFORT_BADGE}${FAST_BADGE}${STYLE_BADGE} ${DIR}${git}${SYNC_SEG}${COUNT_SEG}${pr}"
}
# shrink STRING: STRING cut by as much as line 1 overflows, keeping 5 columns.
shrink() {
  local over=$((WIDTH - COLS + 6)) max
  display_width "$1"
  max=$((WIDTH - over))
  [ "$max" -ge 5 ] || max=5
  truncate "$1" "$max"
}
compose_line1
for drop in style label effort sync dir model branch; do
  fits "$LINE1" && break
  case "$drop" in
    style) STYLE_BADGE="" ;;
    label) PR_LABEL="" ;;
    effort)
      EFFORT_BADGE=""
      FAST_BADGE=""
      ;;
    sync) SYNC_SEG="" ;;
    dir) DIR=$(shrink "$DIR") ;;
    # "Opus 5 (1M context)" keeps its name.
    model) MODEL="${MODEL%% (*}" ;;
    branch) BRANCH=$(shrink "$BRANCH") ;;
  esac
  compose_line1
done

# --- Line 2 segments -------------------------------------------------------
TOK_SEG=" ${DIM}|${RESET} ${TOK_USED}/${TOK_MAX}"
COST_SEG=" ${DIM}|${RESET} ${COST_FMT}"
if [ "$MINS" -ge 60 ]; then
  DUR_FMT="$((MINS / 60))h$((MINS % 60))m"
else
  DUR_FMT="${MINS}m ${SECS}s"
fi
DUR_SEG=" ${DIM}|${RESET} ${DUR_FMT}"

# Hidden when nothing was added or removed.
CHURN_SEG=""
if [ "$LINES_ADD" -gt 0 ] || [ "$LINES_DEL" -gt 0 ]; then
  CHURN_SEG=" ${DIM}|${RESET} ${GREEN}+${LINES_ADD}${RESET}${DIM}/${RESET}${RED}-${LINES_DEL}${RESET}"
fi

# time_left EPOCH: "3d4h", "2h13m" or "13m"; nothing once EPOCH has passed.
time_left() {
  local s=$(($1 - NOW))
  [ "$s" -gt 0 ] || return 0
  if [ "$s" -ge 86400 ]; then
    printf '%dd%dh' $((s / 86400)) $((s % 86400 / 3600))
  elif [ "$s" -ge 3600 ]; then
    printf '%dh%dm' $((s / 3600)) $((s % 3600 / 60))
  elif [ "$s" -ge 60 ]; then
    printf '%dm' $((s / 60))
  else
    printf '<1m'
  fi
}

# Time until the prompt cache goes cold; hidden when caching is off or unknown.
CACHE_SEG=""
if [ "${CACHE_SEEN:-}" = "true" ]; then
  cache_left=$(time_left "$CACHE_EXPIRES")
  if [ "${CACHE_WARM:-}" = "true" ] && [ -n "$cache_left" ]; then
    CACHE_SEG=" ${DIM}|${RESET} ${GREEN}${CACHE_MARK} ${cache_left}${RESET}"
  else
    recache=""
    [ "$RECACHE_TOK" -gt 0 ] && recache=" $(human "$RECACHE_TOK")"
    CACHE_SEG=" ${DIM}|${RESET} ${YELLOW}${COLD_MARK}${recache}${RESET}"
  fi
fi

# Why the prompt cache last missed, for five minutes after the miss.
MISS_SEG=""
if [ -n "${MISS_CAUSE:-}" ] && [ "$MISS_AT" -gt 0 ] && [ $((NOW - MISS_AT)) -lt 300 ]; then
  MISS_SEG=" ${DIM}|${RESET} ${YELLOW}miss: ${MISS_CAUSE}${RESET}"
fi

# Rate limits are absent for non-subscribers.
rl_color() {
  if [ "$1" -ge 90 ]; then
    printf '%s' "$RED"
  elif [ "$1" -ge 70 ]; then
    printf '%s' "$YELLOW"
  else
    printf '%s' "$GREEN"
  fi
}
# rl_pace PCT RESETS_AT WINDOW_SECONDS: points by which usage is ahead of the
# time passed. Under 10 is noise, mostly early in a window.
rl_pace() {
  local left=$(($2 - NOW)) pace
  [ "$left" -gt 0 ] && [ "$left" -le "$3" ] || return 0
  pace=$(($1 - ($3 - left) * 100 / $3))
  [ "$pace" -lt 10 ] || printf ' %s⇡%s%s' "$YELLOW" "$pace" "$RESET"
}
# rl_window LABEL PCT RESETS_AT WINDOW_SECONDS
rl_window() {
  local left=""
  [ "$2" -ge 0 ] || return 0
  [ "$SHOW_RESET" -eq 1 ] && left=$(time_left "$3")
  printf ' %s%s:%s%%%s' "$(rl_color "$2")" "$1" "$2" "$RESET"
  [ "$SHOW_PACE" -eq 0 ] || rl_pace "$2" "$3" "$4"
  [ -z "$left" ] || printf ' %s↻%s%s' "$DIM" "$left" "$RESET"
}
rl_segment() {
  local windows
  windows="$(rl_window 5h "$RL5" "$RL5_AT" 18000)$(rl_window 7d "$RL7" "$RL7_AT" 604800)"
  [ -z "$windows" ] || printf ' %s|%s%s' "$DIM" "$RESET" "$windows"
}
SHOW_RESET=1
SHOW_PACE=1
RL_SEG=$(rl_segment)

compose_line2() {
  LINE2="${BAR_COLOR}${BAR}${RESET} ${PCT_INT}%${TOK_SEG}${COST_SEG}${CHURN_SEG}${DUR_SEG}${CACHE_SEG}${MISS_SEG}${RL_SEG}"
}
compose_line2
for drop in resets miss duration churn cache tokens cost pace; do
  fits "$LINE2" && break
  case "$drop" in
    resets)
      SHOW_RESET=0
      RL_SEG=$(rl_segment)
      ;;
    miss) MISS_SEG="" ;;
    duration) DUR_SEG="" ;;
    churn) CHURN_SEG="" ;;
    cache) CACHE_SEG="" ;;
    tokens) TOK_SEG="" ;;
    cost) COST_SEG="" ;;
    pace)
      SHOW_PACE=0
      RL_SEG=$(rl_segment)
      ;;
  esac
  compose_line2
done

# --- Output ---------------------------------------------------------------
printf '%s\n' "$LINE1"
printf '%s\n' "$LINE2"
