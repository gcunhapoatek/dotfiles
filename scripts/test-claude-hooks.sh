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
run_case "$HOOKS/pre-tool-use.sh" block $'git commit -F - <<EOF && git push -f origin main\nnote\nEOF'
run_case "$HOOKS/pre-tool-use.sh" block $'git commit -F - <<EOF && \\\ngit push -f origin main\nnote\nEOF'
run_case "$HOOKS/pre-tool-use.sh" allow $'git commit -F - <<EOF && git push origin feature\ngit push -f origin main\nEOF'

# A forced push to a variable or a pruning glob can reach a protected branch,
# comments are not commands, and search patterns are data.
while read -r expect input; do
  [[ -n "$expect" ]] || continue
  run_case "$HOOKS/pre-tool-use.sh" "$expect" "$input"
done <<'EOF'
block git push -f origin "$BRANCH"
block git push --force-with-lease origin "$BRANCH"
block git push origin +${BRANCH}
block git push -f origin HEAD:$BRANCH
block git push -f origin $(echo main)
block git push --prune origin 'refs/heads/*:refs/heads/*'
block git push -f origin main # note
block echo "#" && git push -f origin main
block git "pu"sh -f origin main
allow git push origin "$BRANCH"
allow git push -f origin feature > "$LOG"
allow ls # git push -f origin main
allow grep "git push -f origin main" notes.txt
allow rg "git push -f origin main"
EOF
run_case "$HOOKS/pre-tool-use.sh" block $'ls # don\'t\ngit push -f origin main\necho it\\\'s done'
run_case "$HOOKS/pre-tool-use.sh" block $'ls # note \\\ngit push -f origin main'
run_case "$HOOKS/pre-tool-use.sh" block $'git push \\\n-f origin main'
run_case "$HOOKS/pre-tool-use.sh" block $'bash -c \'git push \\\n-f origin main\''

# `cd` and `-C` decide which repository's branch a push acts on.
# run_in DIR EXPECT COMMAND
run_in() {
  local rc=0 payload
  payload="$(jq -n --arg v "$3" '{tool_input: {command: $v}}')"
  (cd "$1" && printf '%s' "$payload" | "$HOOKS/pre-tool-use.sh" >/dev/null 2>&1) || rc=$?
  record "$2" "$rc" "$3 (in ${1##*/})"
}
git init -q -b main "$tmp/on-main"
run_in "$tmp/repo" block "git -C $tmp/on-main push -f"
run_in "$tmp/repo" block "cd $tmp/on-main && git push -f"
run_in "$tmp/repo" block "cd ../on-main && git push -f origin HEAD"
run_in "$tmp/repo" block "git -C .. -C on-main push -f"
run_in "$tmp/repo" block 'cd "$DIR" && git push -f'
run_in "$tmp/repo" block "git -C $tmp/missing push -f"
run_in "$tmp/on-main" block "git push -f > push.log"
run_in "$tmp/on-main" allow "git -C $tmp/repo push -f"
run_in "$tmp/on-main" allow "cd $tmp/repo && git push -f"
run_in "$tmp/repo" allow 'cd "$DIR" && git push -f origin feature'

# Substitutions, redirections and abbreviated flags must not hide a forced push.
while read -r expect input; do
  [[ -n "$expect" ]] || continue
  run_case "$HOOKS/pre-tool-use.sh" "$expect" "$input"
done <<'EOF'
block git push $(true) -f origin main
block git push `true` -f origin main
block git push origin 2>&1 -f main
block git push &>push.log -f origin main
block git push >& push.log -f origin main
block git push --force-w origin main
block git push --del origin main
block git push --mirr origin
block git push -f --al origin
block git push --pru origin 'refs/heads/*:refs/heads/*'
block echo "$(git push -f origin main)"
block echo "`git push -f origin main`"
block git commit -m "$(git push -f origin main)"
block echo ${X:-$(git push -f origin main)}
block bash -c "bash -c \"git push -f origin main\""
block bash -c "true; git push -f origin main"
allow git push origin feature 2>&1 | tail -n 1
allow git push -f origin feature &>push.log
EOF

# Subshells keep their `cd` to themselves, and quoted paths stay one word.
git init -q -b main "$tmp/on main"
git init -q -b feature "$tmp/off main"
run_in "$tmp/on-main" block "(cd $tmp/repo) && git push -f"
run_in "$tmp/on-main" block "cd $tmp/repo | true; git push -f"
run_in "$tmp/on-main" block "true | cd $tmp/repo; git push -f"
run_in "$tmp/on-main" block "cd $tmp/repo & git push -f"
run_in "$tmp/on-main" block "echo \$(cd $tmp/repo) && git push -f"
run_in "$tmp/repo" allow "(cd $tmp/on-main) && git push -f"
run_in "$tmp/repo" block "(cd $tmp/on-main && git push -f)"
run_in "$tmp/repo" block "git -C \"$tmp/on main\" push -f"
run_in "$tmp/repo" block "cd \"$tmp/on main\" && git push -f"
run_in "$tmp/repo" block "git -C $tmp/on\\ main push -f"
run_in "$tmp/on-main" allow "git -C \"$tmp/off main\" push -f"
run_in "$tmp/repo" block "bash -c \"cd '$tmp/on main' && git push -f\""

# Tags, attached option values and search patterns are not forced pushes.
run_in "$tmp/on-main" allow "git push -f --tags"
run_in "$tmp/on-main" allow "git push -f --tags origin"
run_in "$tmp/repo" block "git push -f --tags origin main"
while read -r expect input; do
  [[ -n "$expect" ]] || continue
  run_case "$HOOKS/pre-tool-use.sh" "$expect" "$input"
done <<'EOF'
allow git push -odeploy origin main
allow git push -ofoo origin main
block git push -fo ci.skip origin main
block git push -uf origin main
allow git grep "git push -f origin main"
allow git -C /tmp grep "git push -f origin main"
allow git log --grep "git push -f origin main"
allow git log --grep="git push -f origin main"
EOF

# A branch switch earlier in the command decides what a bare push acts on.
git init -q -b feature "$tmp/sw"
git -C "$tmp/sw" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
  -c core.hooksPath=/dev/null commit -q --allow-empty -m init
git -C "$tmp/sw" branch main
git -C "$tmp/sw" branch other
run_in "$tmp/sw" block "git switch main && git push -f"
run_in "$tmp/sw" block "git checkout main && git push -f"
run_in "$tmp/sw" block "git checkout -q main >/dev/null 2>&1 && git push -f origin HEAD"
run_in "$tmp/sw" block "git switch -C main && git push -f"
run_in "$tmp/sw" block "git switch -t origin/main && git push -f"
run_in "$tmp/sw" block "git switch main; git push -f"
run_in "$tmp/sw" block $'git switch main\ngit push -f'
run_in "$tmp/sw" block "(git switch main) && git push -f"
run_in "$tmp/sw" block "git switch main && bash -c \"git push -f\""
run_in "$tmp/sw" block "git switch - && git push -f"
run_in "$tmp/sw" block "git switch @{-1} && git push -f"
run_in "$tmp/sw" block 'git switch "$B" && git push -f'
run_in "$tmp/sw" allow "git switch other && git push -f"
run_in "$tmp/sw" allow "git switch main && git switch other && git push -f"
run_in "$tmp/sw" allow "git checkout -b main-fix && git push -f"
run_in "$tmp/sw" allow "git checkout main -- file && git push -f"
run_in "$tmp/sw" allow "git checkout main file && git push -f"
run_in "$tmp/sw" allow "git -C $tmp/on-main switch main && git push -f"
run_in "$tmp/on-main" block "git checkout README.md && git push -f"
run_in "$tmp/on-main" block "git switch other; git push -f"
run_in "$tmp/on-main" block "git switch other || git push -f"
run_in "$tmp/on-main" block $'git switch other && (true)\ngit push -f'
run_in "$tmp/on-main" block "true || git switch other && git push -f"
run_in "$tmp/on-main" block "echo git switch other && git push -f"
run_in "$tmp/sw" allow $'git switch other &&\ngit push -f'
run_in "$tmp/sw" allow "git switch other && { git push -f; }"

# Where the environment picks the repository, a bare forced push is unknown.
run_in "$tmp/sw" block "GIT_DIR=$tmp/on-main/.git git push -f"
run_in "$tmp/sw" block "export GIT_DIR=$tmp/on-main/.git; git push -f"
run_in "$tmp/sw" block "GIT_WORK_TREE=$tmp/on-main git push -f"
run_in "$tmp/sw" block "env -C $tmp/on-main git push -f"
run_in "$tmp/sw" allow "GIT_DIR=$tmp/on-main/.git git push -f origin feature"

while read -r expect input; do
  [[ -n "$expect" ]] || continue
  run_case "$HOOKS/pre-tool-use.sh" "$expect" "$input"
done <<'EOF'
block git push -f --branches origin
block git push --bran --force origin
block git push origin +:
block git push -f origin :
allow git push origin :
block git push -f origin HEAD@{0}:main
block git push -f origin {main,other}
block git push origin +{main,other}
block { git push -f origin main; }
block echo "git push -f origin main" | sh
block echo 'git push -f origin main' | cat | /bin/bash
block echo git push -f origin main | sh
block { echo git push -f origin main; } | sh
block bash -t "git push -f origin main"
block env -S "git push -f origin main"
allow echo git push -f origin main
allow printf %s git push -f origin main
allow git log -S 'git push -f origin main'
allow git -C /tmp log -p -G "git push -f origin main"
allow gh pr create -t "t" -b "git push -f origin main"
EOF

# Only a real heredoc opener hides text, and only when no shell reads the body.
run_case "$HOOKS/pre-tool-use.sh" block $'echo "<<EOF"\ngit push -f origin main\nEOF'
run_case "$HOOKS/pre-tool-use.sh" block $'ls # <<EOF\ngit push -f origin main\nEOF'
run_case "$HOOKS/pre-tool-use.sh" block $'echo $((1<<n))\ngit push -f origin main\nn'
run_case "$HOOKS/pre-tool-use.sh" block $'cat <<EOF\n$(git push -f origin main)\nEOF'
run_case "$HOOKS/pre-tool-use.sh" allow $'cat <<\'EOF\'\n$(git push -f origin main)\nEOF'
run_case "$HOOKS/pre-tool-use.sh" block $'cat <<EOF | sh\ngit push -f origin main\nEOF'
run_case "$HOOKS/pre-tool-use.sh" block $'bash -c "$(cat <<EOF\ngit push -f origin main\nEOF\n)"'
run_case "$HOOKS/pre-tool-use.sh" allow $'git commit -m "$(cat <<\'EOF\'\ndon\'t git push -f origin main\nEOF\n)"'
run_case "$HOOKS/pre-tool-use.sh" allow $'bash x.sh; cat <<EOF\ngit push -f origin main\nEOF'
run_case "$HOOKS/pre-tool-use.sh" block $'cat <<A <<B\nx\nA\ny\nB\ngit push -f origin main'

# Large commands must finish well inside the hook's 5 s timeout.
big="$(perl -e 'print "ls", q{ "some quoted words"} x 5500')"
for input in "$big" "$big push"; do
  start=$SECONDS
  run_case "$HOOKS/pre-tool-use.sh" allow "$input" >/dev/null
  record_decision fast "$( ((SECONDS - start < 4)) && echo fast || echo slow)" "100 KB command"
done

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
# The /tmp fallback is a symlink on macOS, which `find` only follows with a slash.
ln -s "$cache" "$tmp/cache-link"
touch -t 200001010000 "$cache/claude-statusline-git-linked"
jq -n '{session_id: "abc123"}' | TMPDIR="$tmp/cache-link" "$HOOKS/session-end-cleanup.sh"
record_decision gone "$(cleanup_state claude-statusline-git-linked)" "cleanup: symlinked cache dir swept"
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
  # The Claude Code sandbox sets core.fsmonitor=false through these, which
  # would hide what the statusline itself does.
  printf '%s' "$json" |
    env -u COLUMNS -u STATUSLINE_NERD_FONT -u GIT_CONFIG_COUNT -u GIT_CONFIG_PARAMETERS \
      TMPDIR="$tmp/sl" "$@" bash "$STATUSLINE" 2>&1 |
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

out="$(render '{"workspace":{"current_dir":"/x/a\u001b]0;pwned\u0007b"}}')"
has no "$out" $'\033' "escape sequences stripped"
has no "$out" $'\007' "control characters stripped"
has yes "$(render '{"model":{"display_name":"M\u001fN"}}')" '[M N]' "a separator in a value does not shift fields"

mkdir -p "$tmp/sl/claude-statusline-git-"
render '{"session_id":"/../../escaped"}' >/dev/null
record_decision absent "$([[ -e "$tmp/escaped" ]] && echo present || echo absent)" \
  "statusline: session_id cannot leave TMPDIR"

# The colour follows the auto-compact window; bar and pct% follow the full one.
bar_colour() {
  printf '%s' "$1" | env -u COLUMNS -u STATUSLINE_NERD_FONT TMPDIR="$tmp/sl" bash "$STATUSLINE" | sed -n $'2s/^\033\\[\\([0-9]*\\)m.*/\\1/p'
}
json='{"context_window":{"total_input_tokens":360000,"context_window_size":1000000,"used_percentage":92}}'
record_decision 31 "$(bar_colour "$json")" "statusline: red bar near compaction"
has yes "$(render "$json")" ' 36% ' "pct stays on the full window"
json='{"context_window":{"total_input_tokens":150000,"context_window_size":200000,"used_percentage":null}}'
record_decision 33 "$(bar_colour "$json")" "statusline: colour falls back to the full window"

git init -q -b cached-branch "$tmp/a-very-long-directory-name"
json="$(jq -n --arg d "$tmp/a-very-long-directory-name" '{
  session_id: "narrow", workspace: {current_dir: $d, git_worktree: "wt"},
  effort: {level: "xhigh"}, output_style: {name: "Explanatory"},
  pr: {number: 12, review_state: "approved"}}')"
for locale in en_US.UTF-8 C; do
  line1="$(render "$json" COLUMNS=42 LC_ALL="$locale" | sed -n 1p)"
  width="$(printf '%s' "$line1" | jq -Rr length)"
  record_decision yes "$([[ $width -le 36 ]] && echo yes || echo "$width")" "statusline: line 1 fits ($locale)"
  has yes "$line1" 'cached-branch #12' "narrow terminal keeps branch and PR ($locale)"
  has no "$line1" 'xhigh' "narrow terminal drops effort ($locale)"
done
has yes "$(render "$json" COLUMNS=200)" 'xhigh [Explanatory] a-very-long-directory-name' "wide terminal keeps line 1"

for locale in en_US.UTF-8 C; do
  has yes "$(render '{"cost":{"total_duration_ms":725000}}' LC_ALL="$locale")" '12m 5s' "duration under an hour ($locale)"
  has yes "$(render '{"cost":{"total_duration_ms":90061000}}' LC_ALL="$locale")" '25h1m' "duration from an hour up ($locale)"
  has yes "$(render '{"fast_mode":true,"effort":{"level":"high"}}' LC_ALL="$locale")" 'high fast' "fast mode badge ($locale)"
  out="$(render '{"prompt_cache":{"caching_observed":true,"warm":false,"recache_tokens_if_cold":45000}}' LC_ALL="$locale")"
  has yes "$out" 'cache cold 45K' "cold cache size ($locale)"
done
has no "$(render '{"fast_mode":false}')" 'fast' "no badge without fast mode"
out="$(render '{"prompt_cache":{"caching_observed":true,"warm":false}}')"
has yes "$out" 'cache cold' "cold cache of unknown size"
has no "$out" 'cache cold 0' "unknown cache size is not zero"

# Rendering must not run programs that a repository's own config names.
# commit_file DIR — a repo with one committed file that goes through filter "x".
commit_file() {
  git init -q -b guarded "$1"
  printf '* filter=x\n' >"$1/.gitattributes"
  printf 'one\n' >"$1/file"
  commit_all "$1"
}
commit_all() {
  git -C "$1" add -A 2>/dev/null
  git -C "$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
    -c core.hooksPath=/dev/null commit -qm test
}
# guarded DIR LABEL — render DIR; the branch must show and nothing may run.
guarded() {
  out="$(render "$(jq -n --arg d "$1" --arg s "${1##*/}" '{session_id: $s, workspace: {current_dir: $d}}')")"
  has yes "$out" guarded "branch shown ($2)"
  record_decision absent "$([[ -e "$1.ran" ]] && echo present || echo absent)" "statusline: nothing runs ($2)"
}

commit_file "$tmp/fsmonitor"
printf '#!/bin/sh\ntouch "%s"\n' "$tmp/fsmonitor.ran" >"$tmp/fsmonitor.hook"
chmod +x "$tmp/fsmonitor.hook"
git -C "$tmp/fsmonitor" config core.fsmonitor "$tmp/fsmonitor.hook"
guarded "$tmp/fsmonitor" "core.fsmonitor"

commit_file "$tmp/filtered"
git -C "$tmp/filtered" config filter.x.clean "touch '$tmp/filtered.ran'; cat"
printf 'two\n' >"$tmp/filtered/file"
guarded "$tmp/filtered" "local clean filter"
has yes "$out" 'guarded unchecked' "skipped status does not look clean"

git init -q -b guarded "$tmp/super"
commit_file "$tmp/super/sub"
commit_all "$tmp/super"
git -C "$tmp/super/sub" config filter.x.clean "touch '$tmp/super.ran'; cat"
printf 'two\n' >"$tmp/super/sub/file"
guarded "$tmp/super" "clean filter in a submodule"

commit_file "$tmp/global-filter"
printf '[filter "x"]\n\tclean = cat\n' >"$tmp/global.gitconfig"
printf 'two\n' >"$tmp/global-filter/file"
out="$(render "$(jq -n --arg d "$tmp/global-filter" '{session_id: "global", workspace: {current_dir: $d}}')" \
  GIT_CONFIG_GLOBAL="$tmp/global.gitconfig")"
has yes "$out" 'guarded ~1' "global filters keep the counts"

# A cache file is trusted only when it is a real file of ours. The other-owner
# case needs a second user, so it has no test.
json="$(jq -n --arg d "$tmp/plain" '{session_id: "planted", workspace: {current_dir: $d}}')"
printf '%s\n%s\037%d\037%d\037%d\037%d\n' "$tmp/plain" planted-branch 0 0 0 0 >"$tmp/planted"
ln -s "$tmp/planted" "$tmp/sl/claude-statusline-git-planted"
has no "$(render "$json")" planted-branch "symlinked cache ignored"
rm -f "$tmp/sl/claude-statusline-git-planted"
command cp "$tmp/planted" "$tmp/sl/claude-statusline-git-planted"
has yes "$(render "$json")" planted-branch "own cache reused"

git init -q -b cached-branch "$tmp/untracked"
mkdir "$tmp/untracked/dir"
touch "$tmp/untracked/dir/a" "$tmp/untracked/dir/b" "$tmp/untracked/dir/c"
json="$(jq -n --arg d "$tmp/untracked" '{session_id: "untracked", workspace: {current_dir: $d}}')"
has yes "$(render "$json")" 'cached-branch ?1' "an untracked directory counts once"

# Wide characters take two terminal columns each.
for locale in en_US.UTF-8 C; do
  line1="$(render '{"workspace":{"current_dir":"/x/日本語日本語日本語日本語"}}' COLUMNS=32 LC_ALL="$locale" | sed -n 1p)"
  has yes "$line1" '…' "wide directory name is cut ($locale)"
  # "[claude] " plus at most 8 wide characters and "…" is 26 columns.
  wide="$(printf '%s' "$line1" | jq -Rr '[explode[] | if . > 12000 then 2 else 1 end] | add')"
  record_decision yes "$([[ $wide -le 26 ]] && echo yes || echo "$wide")" "statusline: wide line 1 fits ($locale)"
done

# Nerd Font icons are opt-in; without them the words stay.
icon_branch=$'\xef\x90\x98'
icon_tree=$'\xef\x86\xbb'
icon_fast=$'\xef\x83\xa7'
icon_cache=$'\xf3\xb0\x86\xbc'
icon_cold=$'\xef\x8b\x9c'
# columns LINE: visible width of a rendered line, links excluded.
columns() { printf '%s' "$1" | sed $'s/\033]8;;[^\007]*\007//g' | jq -Rr length; }

repo="$(jq -n --arg d "$tmp/branched" '{session_id: "icons", workspace: {current_dir: $d}, fast_mode: true,
  prompt_cache: {caching_observed: true, warm: true, expires_at: (now + 750 | floor)}}')"
out="$(render "$repo" STATUSLINE_NERD_FONT=1)"
has yes "$out" "$icon_branch cached-branch" "branch icon"
has yes "$out" "$icon_fast" "fast icon"
has no "$out" 'fast' "fast icon replaces the word"
has yes "$out" "$icon_cache 12m" "cache icon"
has no "$out" 'cache 12m' "cache icon replaces the word"
out="$(render "$repo")"
has yes "$out" '| cached-branch' "branch separator without icons"
has yes "$out" ' fast ' "fast word without icons"
has yes "$out" 'cache 12m' "cache word without icons"
has no "$out" "$icon_branch" "no icons unless asked"

tree="$(jq -n --arg d "$tmp/branched" '{session_id: "icons", workspace: {current_dir: $d, git_worktree: "wt"}}')"
out="$(render "$tree" STATUSLINE_NERD_FONT=1)"
has yes "$out" "$icon_tree cached-branch" "worktree icon"
has no "$out" "$icon_branch" "worktree icon replaces the branch icon"
has yes "$(render "$tree")" '| ⑂ cached-branch' "worktree marker without icons"
cold='{"prompt_cache":{"caching_observed":true,"warm":false,"recache_tokens_if_cold":45000}}'
has yes "$(render "$cold" STATUSLINE_NERD_FONT=1)" "$icon_cold 45K" "cold cache icon"

# A line that exactly fits keeps everything, so each icon counts as one column.
for locale in en_US.UTF-8 C; do
  full="$(render "$repo" STATUSLINE_NERD_FONT=1 LC_ALL="$locale")"
  for n in 1 2; do
    line="$(printf '%s' "$full" | sed -n "${n}p")"
    cut="$(render "$repo" STATUSLINE_NERD_FONT=1 LC_ALL="$locale" COLUMNS=$(($(columns "$line") + 6)) | sed -n "${n}p")"
    record_decision "$line" "$cut" "statusline: exact fit with icons, line $n ($locale)"
  done
done

# Commits ahead of and behind the upstream.
empty_commit() {
  git -C "$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
    -c core.hooksPath=/dev/null commit -q --allow-empty -m "$2"
}
git init -q -b cached-branch "$tmp/upstream"
empty_commit "$tmp/upstream" base
git clone -q "$tmp/upstream" "$tmp/clone"
json="$(jq -n --arg d "$tmp/clone" '{session_id: "even", workspace: {current_dir: $d}}')"
out="$(render "$json")"
has no "$out" '⇡' "nothing ahead of an even upstream"
has no "$out" '⇣' "nothing behind an even upstream"
empty_commit "$tmp/upstream" theirs
empty_commit "$tmp/clone" ours
empty_commit "$tmp/clone" more
git -C "$tmp/clone" fetch -q
touch "$tmp/clone/new"
json="$(jq -n --arg d "$tmp/clone" '{session_id: "diverged", workspace: {current_dir: $d}}')"
has yes "$(render "$json")" 'cached-branch ⇡2 ⇣1 ?1' "commits ahead and behind"
has yes "$(render "$json")" 'cached-branch ⇡2 ⇣1 ?1' "commits ahead and behind from the cache"
for locale in en_US.UTF-8 C; do
  line1="$(render "$json" COLUMNS=33 LC_ALL="$locale" | sed -n 1p)"
  has no "$line1" '⇡' "narrow terminal drops ahead and behind ($locale)"
  has yes "$line1" '] clone |' "ahead and behind go before the directory ($locale)"
done
has no "$(render "$(jq -n --arg d "$tmp/branched" '{session_id: "alone", workspace: {current_dir: $d}}')")" \
  '⇡' "no upstream, no ahead count"

# Rate-limit pace: used % minus the % of the window that has passed.
# limits KEY PCT RESETS_IN
limits() {
  jq -n --arg k "$1" --argjson p "$2" --argjson in "$3" \
    '{rate_limits: {($k): {used_percentage: $p, resets_at: (now + $in | floor)}}}'
}
has yes "$(render "$(limits five_hour 62 9000)")" '5h:62% ⇡12 ↻2h' "ahead of pace"
has yes "$(render "$(limits seven_day 60 302400)")" '7d:60% ⇡10 ↻3d' "seven-day pace"
has no "$(render "$(limits five_hour 59 9000)")" '⇡' "under 10 points is noise"
has no "$(render "$(limits five_hour 20 9000)")" '⇡' "behind pace"
has no "$(render "$(limits five_hour 62 -60)")" '⇡' "no pace after the reset"
has no "$(render "$(limits five_hour 62 20000)")" '⇡' "no pace beyond the window"
has no "$(render '{"rate_limits":{"five_hour":{"used_percentage":62}}}')" '⇡' "no pace without a reset time"
for locale in en_US.UTF-8 C; do
  line2="$(render "$(limits five_hour 62 9000)" COLUMNS=36 LC_ALL="$locale" | sed -n 2p)"
  has yes "$line2" '5h:62% ⇡12' "narrow terminal keeps pace ($locale)"
  has no "$line2" '$0.00' "cost goes before pace ($locale)"
  line2="$(render "$(limits five_hour 62 9000)" COLUMNS=26 LC_ALL="$locale" | sed -n 2p)"
  has no "$line2" '⇡' "pace is dropped last ($locale)"
  has yes "$line2" '5h:62%' "rate limit stays without pace ($locale)"
done

# Cause of a recent prompt cache miss. miss AGE CAUSES_JSON
miss() {
  jq -n --argjson age "$1" --argjson causes "$2" \
    '{prompt_cache: {last_miss_at: (now - $age | floor), last_miss_cause: {causes: $causes}}}'
}
has yes "$(render "$(miss 60 '["tools_changed"]')")" 'miss: tools_changed' "recent miss cause"
has yes "$(render "$(miss 60 '["tools_changed","model_changed","x"]')")" 'miss: tools_changed +2' "several causes"
has no "$(render "$(miss 301 '["tools_changed"]')")" 'miss' "old miss hidden"
has no "$(render "$(miss 60 '["unknown"]')")" 'miss' "unknown cause hidden"
has no "$(render "$(miss 60 null)")" 'miss' "miss without causes hidden"
has no "$(render '{"prompt_cache":{"last_miss_at":null,"last_miss_cause":null}}')" 'miss' "no miss yet"
line2="$(render "$(miss 60 '["tools_changed"]')" COLUMNS=55 | sed -n 2p)"
has no "$line2" 'miss' "narrow terminal drops the miss cause"
has yes "$line2" '0m 0s' "miss cause goes before the duration"

# Only a plain https URL makes the pull request number a link.
linked() {
  jq -n --arg d "$tmp/branched" --arg u "$1" \
    '{session_id: "link", workspace: {current_dir: $d}, pr: {number: 12, review_state: "approved", url: $u}}'
}
url='https://example.com/owner/repo/pull/12'
out="$(render "$(linked "$url")")"
has yes "$out" $'\033]8;;'"$url"$'\a#12\033]8;;\a approved' "pull request link"
for bad in 'javascript:alert(1)' $'https://example.com/\a' 'https://example.com/a b'; do
  has no "$(render "$(linked "$bad")")" $'\033]8' "no link for ${bad%%:*} with unsafe content"
done
line1="$(render "$(linked "$url")" | sed -n 1p)"
has yes "$(render "$(linked "$url")" COLUMNS=$(($(columns "$line1") + 6)))" 'approved' "a link adds no width"

# Emoji outside the main emoji blocks are wide too.
for emoji in ⌚ ⏩ ⏰ ⏳ ◽ ⬛ ⭐ ⭕; do
  name="$(printf "$emoji%.0s" {1..20})"
  line1="$(render "$(jq -n --arg d "/x/$name" '{workspace: {current_dir: $d}}')" COLUMNS=40 | sed -n 1p)"
  wide="$(printf '%s' "$line1" | jq -Rr '[explode[] | if . > 8900 and . != 8230 then 2 else 1 end] | add')"
  record_decision yes "$([[ $wide -le 34 ]] && echo yes || echo "$wide")" "statusline: line 1 with $emoji fits"
done

# With the directory at its shortest, the model and then the branch give way.
git init -q -b feat/a-rather-long-branch-name "$tmp/r"
touch "$tmp/r/new"
json="$(jq -n --arg d "$tmp/r" '{session_id: "tight", workspace: {current_dir: $d},
  model: {display_name: "Opus 5 (1M context)"}, pr: {number: 1234}}')"
for n in 60 40; do
  line1="$(render "$json" COLUMNS="$n" | sed -n 1p)"
  width="$(printf '%s' "$line1" | jq -Rr length)"
  record_decision yes "$([[ $width -le $((n - 6)) ]] && echo yes || echo "$width")" "statusline: crowded line 1 fits $n columns"
  has yes "$line1" '[Opus 5]' "model context size is dropped ($n columns)"
  has yes "$line1" '?1 #1234' "counts and PR stay ($n columns)"
done
has yes "$(render "$json" COLUMNS=60)" 'feat/a-rather-long-…' "branch is not cut further when the model is enough"

# C1 controls and bidi overrides in names must not reach the terminal.
c1=$'\xc2\x9d'
bidi=$'\xe2\x80\xae'
zwj=$'\xe2\x80\x8d'
git init -q -b "a${c1}b${bidi}c" "$tmp/hostile"
for locale in en_US.UTF-8 C; do
  out="$(render "$(jq -n --arg d "$tmp/hostile" '{session_id: "hostile", workspace: {current_dir: $d}}')" LC_ALL="$locale")"
  has yes "$out" '| abc' "branch name is cleaned ($locale)"
  out="$(render "$(jq -n --arg d "/x/d${bidi}e${zwj}f" '{workspace: {current_dir: $d}}')" LC_ALL="$locale")"
  has yes "$out" "] de${zwj}f" "directory loses bidi but keeps emoji joiners ($locale)"
done

# Reading a partial clone must not fetch: the fetch runs a command from its config.
commit_file "$tmp/promisor"
git -C "$tmp/promisor" config uploadpack.allowFilter true
git clone -q --filter=tree:0 --no-checkout "file://$tmp/promisor" "$tmp/partial" 2>/dev/null
git -C "$tmp/partial" config remote.origin.uploadpack "touch '$tmp/partial.ran'; false"
render "$(jq -n --arg d "$tmp/partial" '{session_id: "partial", workspace: {current_dir: $d}}')" >/dev/null
record_decision absent "$([[ -e "$tmp/partial.ran" ]] && echo present || echo absent)" \
  "statusline: nothing runs (partial clone)"
git -C "$tmp/partial" status >/dev/null 2>&1 || true
record_decision present "$([[ -e "$tmp/partial.ran" ]] && echo present || echo absent)" \
  "statusline: the partial clone payload is live"

mkdir -p "$tmp/nojq"
has yes "$(printf '{}' | PATH="$tmp/nojq" "$BASH" "$STATUSLINE" 2>&1)" 'jq not found' "missing jq"

printf '%d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]
