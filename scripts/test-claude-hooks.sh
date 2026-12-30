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
    env -u COLUMNS -u GIT_CONFIG_COUNT -u GIT_CONFIG_PARAMETERS TMPDIR="$tmp/sl" "$@" bash "$STATUSLINE" 2>&1 |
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
  printf '%s' "$1" | env -u COLUMNS TMPDIR="$tmp/sl" bash "$STATUSLINE" | sed -n $'2s/^\033\\[\\([0-9]*\\)m.*/\\1/p'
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

mkdir -p "$tmp/nojq"
has yes "$(printf '{}' | PATH="$tmp/nojq" "$BASH" "$STATUSLINE" 2>&1)" 'jq not found' "missing jq"

printf '%d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]
