#!/usr/bin/env bash
# Regression tests for the Claude Code hooks under claude/.claude/hooks. Each
# PreToolUse case is "block|allow <command>"; the command is wrapped in the JSON
# the harness sends on stdin and the hook's exit code is checked (2 = blocked).
# Cases live in heredocs so dangerous literals never appear on a command line.

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS="$DOTFILES_DIR/claude/.claude/hooks"

pass=0
fail=0

tmp="$(mktemp -d "${TMPDIR:-/tmp}/claude-hooks-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

# record EXPECT RC LABEL — tally one result; block means exit 2, allow means 0.
record() {
  local expect="$1" rc="$2" label="$3"
  if { [[ "$expect" == block && $rc -eq 2 ]]; } || { [[ "$expect" == allow && $rc -eq 0 ]]; }; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL (want %s, got exit %s): %s\n' "$expect" "$rc" "$label" >&2
  fi
}

# record_decision WANT GOT LABEL — tally a string comparison.
record_decision() {
  if [[ "$1" == "$2" ]]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL (want %s, got %s): %s\n' "$1" "$2" "$3" >&2
  fi
}

# run_case HOOK EXPECT COMMAND
run_case() {
  local hook="$1" expect="$2" input="$3" payload rc=0
  payload="$(jq -n --arg v "$input" '{tool_input: {command: $v}}')"
  printf '%s' "$payload" | "$hook" >/dev/null 2>&1 || rc=$?
  record "$expect" "$rc" "$input"
}

# --- pre-tool-use.sh (Bash) -------------------------------------------------
while read -r expect input; do
  [[ -n "$expect" ]] || continue
  run_case "$HOOKS/pre-tool-use.sh" "$expect" "$input"
done <<'EOF'
block git push --force origin main
block git push origin +main
block git push --force origin "main"
block git push --mirror origin
block git push -f origin 'refs/heads/*:refs/heads/*'
block git push origin +refs/heads/*:refs/heads/*
block git push --delete origin main
block git push origin :main
block git push -f origin HEAD:main
block git -C /tmp push -f origin main
block /usr/bin/git push -f origin main
block \git push -f origin master
block bash -c "git push -f origin main"
block ssh host "git push -f origin main"
block cd x && git push -f origin prod
block (git push -f origin release)
block git --git-dir /tmp/.git push -f origin main
block git --work-tree /tmp push -f origin main
block git push -f origin heads/main
allow git --git-dir /tmp/.git push origin feature
allow git push -f origin heads/feature
allow git push origin feature
allow git push origin main
allow git push --force-with-lease origin feature
allow git push origin HEAD:feature
allow git push --mirror-ish-branch-name-is-not-a-flag origin
allow git commit -m "git push -f origin main"
allow git commit -am "git push -f origin main"
allow gh pr create --title "t" --body "git push -f origin main"
allow echo "git push -f origin main"
allow ls | grep x
EOF

# A bare force push depends on the checked-out branch.
git init -q -b main "$tmp/repo"
payload="$(jq -n '{tool_input: {command: "git push -f"}}')"
rc=0
(cd "$tmp/repo" && printf '%s' "$payload" | "$HOOKS/pre-tool-use.sh" >/dev/null 2>&1) || rc=$?
record block "$rc" "bare git push -f while main is checked out"
at_payload="$(jq -n '{tool_input: {command: "git push -f origin @"}}')"
rc=0
(cd "$tmp/repo" && printf '%s' "$at_payload" | "$HOOKS/pre-tool-use.sh" >/dev/null 2>&1) || rc=$?
record block "$rc" "git push -f origin @ while main is checked out"
plus_head_payload="$(jq -n '{tool_input: {command: "git push origin +HEAD"}}')"
rc=0
(cd "$tmp/repo" && printf '%s' "$plus_head_payload" | "$HOOKS/pre-tool-use.sh" >/dev/null 2>&1) || rc=$?
record block "$rc" "git push origin +HEAD while main is checked out"
plus_at_payload="$(jq -n '{tool_input: {command: "git push origin +@"}}')"
rc=0
(cd "$tmp/repo" && printf '%s' "$plus_at_payload" | "$HOOKS/pre-tool-use.sh" >/dev/null 2>&1) || rc=$?
record block "$rc" "git push origin +@ while main is checked out"
git -C "$tmp/repo" checkout -q -b feature
rc=0
(cd "$tmp/repo" && printf '%s' "$payload" | "$HOOKS/pre-tool-use.sh" >/dev/null 2>&1) || rc=$?
record allow "$rc" "bare git push -f on a feature branch"
rc=0
(cd "$tmp/repo" && printf '%s' "$plus_head_payload" | "$HOOKS/pre-tool-use.sh" >/dev/null 2>&1) || rc=$?
record allow "$rc" "git push origin +HEAD on a feature branch"

# A heredoc is data, unless it feeds a shell. A body line ending in a backslash
# must not swallow its terminator.
run_case "$HOOKS/pre-tool-use.sh" allow $'git commit -F - <<EOF\nnote: git push -f origin main \\\nEOF'
run_case "$HOOKS/pre-tool-use.sh" block $'bash <<EOF\ngit push -f origin main\nEOF'

# --- post-tool-use-shell-lint.sh --------------------------------------------
# lint_case WANT FILE — WANT is "report" (additionalContext emitted) or "silent".
lint_case() {
  local want="$1" file="$2" out got=silent
  out="$(jq -n --arg f "$file" '{tool_input: {file_path: $f}}' | "$HOOKS/post-tool-use-shell-lint.sh" 2>/dev/null)" || true
  [[ -n "$out" ]] && got=report
  record_decision "$want" "$got" "lint hook: ${file#"$tmp"/}"
}

printf '#!/usr/bin/env bash\necho ok\n' >"$tmp/good.sh"
printf '#!/usr/bin/env bash\nif then\n' >"$tmp/bad.sh"
printf 'for f in *(.); do echo "$f"; done\n' >"$tmp/zsh-only.zsh"
printf 'for f in *(.); do echo "$f"; done\n' >"$tmp/zsh-only.sh"
printf '#!/usr/bin/env bash\nif then\n' >"$tmp/shebang.txt"
printf 'not a shell script (\n' >"$tmp/notes.txt"
lint_case silent "$tmp/good.sh"
lint_case report "$tmp/bad.sh"
lint_case silent "$tmp/zsh-only.zsh"
lint_case report "$tmp/zsh-only.sh"
lint_case report "$tmp/shebang.txt"
lint_case silent "$tmp/notes.txt"
lint_case silent "$tmp/does-not-exist.sh"

# --- session-end-cleanup.sh -------------------------------------------------
cache="$tmp/cache"
mkdir -p "$cache/claude-statusline-git-"
touch "$cache/claude-statusline-git-abc123" "$cache/claude-statusline-git-abc123.4242" \
  "$cache/claude-statusline-git-other" "$cache/claude-statusline-git-stale" "$cache/victim"
touch -t 200001010000 "$cache/claude-statusline-git-stale"
jq -n '{session_id: "abc123"}' | TMPDIR="$cache" "$HOOKS/session-end-cleanup.sh"
cleanup_state() { [[ -e "$cache/$1" ]] && echo present || echo gone; }
record_decision gone "$(cleanup_state claude-statusline-git-abc123)" "cleanup: own cache removed"
record_decision gone "$(cleanup_state claude-statusline-git-abc123.4242)" "cleanup: interrupted temp file removed"
record_decision present "$(cleanup_state claude-statusline-git-other)" "cleanup: other session's fresh cache kept"
record_decision gone "$(cleanup_state claude-statusline-git-stale)" "cleanup: stale cache swept"
# A traversal id must not reach files outside the cache-name prefix.
jq -n '{session_id: "/../victim"}' | TMPDIR="$cache" "$HOOKS/session-end-cleanup.sh"
record_decision present "$(cleanup_state victim)" "cleanup: session_id with .. ignored"

# --- Internal errors must fail closed ---------------------------------------
# A malformed payload makes jq fail; only exit 2 blocks, so the hook must map
# internal failures to 2 itself instead of relying on settings.json onFailure.
rc=0
printf 'not json' | "$HOOKS/pre-tool-use.sh" >/dev/null 2>&1 || rc=$?
record block "$rc" "pre-tool-use.sh with a malformed payload"

# --- statusline.sh ----------------------------------------------------------
# An unwritable cache dir must degrade to uncached git status, not crash.
rc=0
out="$(printf '{"workspace":{"current_dir":"%s"},"session_id":"t"}' "$DOTFILES_DIR" |
  TMPDIR=/nonexistent/claude-test bash "$DOTFILES_DIR/claude/.claude/statusline.sh" 2>&1)" || rc=$?
[[ "$out" == *"unbound variable"* ]] && rc=1
record allow "$rc" "statusline.sh with an unwritable TMPDIR"

STATUSLINE="$DOTFILES_DIR/claude/.claude/statusline.sh"
mkdir -p "$tmp/sl" "$tmp/plain" "$tmp/gnubin"
git init -q -b cached-branch "$tmp/branched"

# render JSON [VAR=value...] — run the statusline and strip the colours.
render() {
  local json="$1"
  shift
  printf '%s' "$json" | env -u COLUMNS TMPDIR="$tmp/sl" "$@" bash "$STATUSLINE" 2>&1 |
    sed $'s/\033\\[[0-9;]*m//g'
}
# has WANT TEXT NEEDLE LABEL — WANT is yes or no.
has() {
  local got=no
  [[ "$2" == *"$3"* ]] && got=yes
  record_decision "$1" "$got" "statusline: $4"
}

# GNU `stat -f` prints file system details to stdout, then fails.
cat >"$tmp/gnubin/stat" <<'EOF'
#!/bin/sh
if [ "$1" = -f ]; then echo '  File: "x"'; exit 1; fi
date +%s
EOF
chmod +x "$tmp/gnubin/stat"
json="$(jq -n --arg d "$tmp/branched" '{session_id: "gnu", workspace: {current_dir: $d}}')"
render "$json" PATH="$tmp/gnubin:$PATH" >/dev/null
has yes "$(render "$json" PATH="$tmp/gnubin:$PATH")" cached-branch "cached run with GNU stat"

json="$(jq -n --arg d "$tmp/plain" '{session_id: "gnu", workspace: {current_dir: $d}}')"
has no "$(render "$json")" cached-branch "cache not reused for another cwd"

out="$(render '{"cost":{"total_cost_usd":1.2345}}' LC_ALL=de_DE.UTF-8)"
has yes "$out" '$1.23' "cost under a comma-decimal locale"

out="$(render '{"effort":{"level":"xhigh"},"output_style":{"name":"Explanatory"}}')"
has yes "$out" 'xhigh [Explanatory]' "badges are separated"

has yes "$(render '{"workspace":{"current_dir":"C:\\Users\\me\\proj"}}')" '] proj' "Windows path"
has yes "$(render '{"workspace":{"current_dir":"/"}}')" '] /' "root directory"

now="$(date +%s)"
json="$(jq -n --arg d "$tmp/branched" --argjson now "$now" '{
  session_id: "full", workspace: {current_dir: $d},
  context_window: {total_input_tokens: 150000, context_window_size: 1000000},
  cost: {total_cost_usd: 12.5, total_duration_ms: 3600000, total_lines_added: 500, total_lines_removed: 20},
  rate_limits: {five_hour: {used_percentage: 23.5, resets_at: ($now + 7990)},
                seven_day: {used_percentage: 41.2, resets_at: ($now + 273600)}},
  prompt_cache: {caching_observed: true, warm: true, expires_at: ($now + 750)},
  pr: {number: 12, review_state: "approved"}}')"
out="$(render "$json")"
has yes "$out" '#12 approved' "pull request badge"
has yes "$out" 'cache 12m' "warm prompt cache"
has yes "$out" '5h:23% ↻2h1' "rate limit reset time"
for locale in en_US.UTF-8 C; do
  line2="$(render "$json" COLUMNS=60 LC_ALL="$locale" | sed -n 2p)"
  has yes "$line2" '7d:41%' "narrow terminal keeps rate limits ($locale)"
  has no "$line2" '+500' "narrow terminal drops churn ($locale)"
done

mkdir -p "$tmp/nojq"
has yes "$(printf '{}' | PATH="$tmp/nojq" "$BASH" "$STATUSLINE" 2>&1)" 'jq not found' "missing jq"

printf '%d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]
