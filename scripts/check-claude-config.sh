#!/usr/bin/env bash
# Validate the Claude Code config tracked in this repo: JSON parses, hook and
# statusline scripts pass bash -n and shellcheck, every SKILL.md has the
# frontmatter Claude Code needs, and the hook regression tests pass.

set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLAUDE_DIR="$DOTFILES_DIR/claude/.claude"

fail=0
problem() {
  printf '  %s\n' "$1" >&2
  fail=1
}

for f in "$CLAUDE_DIR/settings.json" "$DOTFILES_DIR/agents/.agents/.skill-lock.json"; do
  jq empty "$f" 2>/dev/null || problem "invalid JSON: ${f#"$DOTFILES_DIR"/}"
done

for f in "$CLAUDE_DIR"/hooks/*.sh "$CLAUDE_DIR/statusline.sh"; do
  rel="${f#"$DOTFILES_DIR"/}"
  bash -n "$f" 2>/dev/null || problem "syntax error: $rel"
  shellcheck -S error "$f" >/dev/null 2>&1 || problem "shellcheck error: $rel"
done

# Frontmatter is the block between the first two `---` lines.
for f in "$CLAUDE_DIR"/skills/*/SKILL.md "$DOTFILES_DIR"/.claude/skills/*/SKILL.md; do
  [[ -f "$f" ]] || continue
  rel="${f#"$DOTFILES_DIR"/}"
  front="$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1' "$f")"
  [[ -n "$front" ]] || { problem "missing frontmatter: $rel"; continue; }
  grep -q '^name:' <<<"$front" || problem "frontmatter lacks name: $rel"
  grep -q '^description:' <<<"$front" || problem "frontmatter lacks description: $rel"
done

"$DOTFILES_DIR/scripts/test-claude-hooks.sh" >/dev/null || problem "hook tests failed: run scripts/test-claude-hooks.sh"

exit "$fail"
