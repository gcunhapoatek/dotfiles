#!/usr/bin/env bash
# Validate the Claude Code config tracked in this repo: JSON parses, every file
# settings.json points at exists (and hooks are executable), hook, statusline
# and repo scripts pass bash -n and shellcheck, every agent and SKILL.md has
# the frontmatter Claude Code needs, and the hook regression tests pass.

set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLAUDE_DIR="$DOTFILES_DIR/claude/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"

fail=0
problem() {
  printf '  %s\n' "$1" >&2
  fail=1
}

for f in "$SETTINGS" "$DOTFILES_DIR/agents/.agents/.skill-lock.json"; do
  jq empty "$f" 2>/dev/null || problem "invalid JSON: ${f#"$DOTFILES_DIR"/}"
done

# Every $HOME/.claude/<path> that settings.json runs must exist in the stow
# package; hooks are executed directly, so they need the exec bit too.
refs="$(jq -r '[.hooks[][].hooks[].command, .statusLine.command] | .[] | select(. != null)' "$SETTINGS" 2>/dev/null |
  grep -o '\$HOME/\.claude/[^" ]*')"
while IFS= read -r ref; do
  [[ -n "$ref" ]] || continue
  rel="${ref#\$HOME/.claude/}"
  if [[ ! -f "$CLAUDE_DIR/$rel" ]]; then
    problem "settings.json references a missing file: $ref"
  elif [[ "$rel" == hooks/* && ! -x "$CLAUDE_DIR/$rel" ]]; then
    problem "hook is not executable: claude/.claude/$rel"
  fi
done <<<"$refs"

have_shellcheck=1
command -v shellcheck >/dev/null 2>&1 || {
  have_shellcheck=0
  problem "shellcheck is not installed (brew bundle installs it)"
}

for f in "$CLAUDE_DIR"/hooks/*.sh "$CLAUDE_DIR/statusline.sh" "$DOTFILES_DIR"/scripts/*.sh; do
  rel="${f#"$DOTFILES_DIR"/}"
  bash -n "$f" 2>/dev/null || problem "syntax error: $rel"
  if [[ $have_shellcheck -eq 1 ]]; then
    out="$(shellcheck -S error "$f" 2>&1)" || problem "shellcheck error: $rel
$(sed 's/^/    /' <<<"$out")"
  fi
done

# Frontmatter is the block between the first two `---` lines.
for f in "$CLAUDE_DIR"/agents/*.md "$CLAUDE_DIR"/skills/*/SKILL.md "$DOTFILES_DIR"/.claude/skills/*/SKILL.md; do
  [[ -f "$f" ]] || continue
  rel="${f#"$DOTFILES_DIR"/}"
  front="$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1' "$f")"
  [[ -n "$front" ]] || { problem "missing frontmatter: $rel"; continue; }
  grep -q '^name:' <<<"$front" || problem "frontmatter lacks name: $rel"
  grep -q '^description:' <<<"$front" || problem "frontmatter lacks description: $rel"
done

out="$("$DOTFILES_DIR/scripts/test-claude-hooks.sh" 2>&1)" || problem "hook tests failed:
$(sed 's/^/    /' <<<"$out")"

exit "$fail"
