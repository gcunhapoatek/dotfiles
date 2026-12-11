#!/usr/bin/env bash
# Third-party agent skills recorded in the tracked global skills lock
# (agents/.agents/.skill-lock.json, stowed to ~/.agents/.skill-lock.json).
#   install  add every locked skill globally for Claude Code
#   check    fail if a locked skill isn't installed in ~/.agents/skills/
# The skills CLI only restores project locks (`skills install`), not the
# global one, so this replays `skills add` per entry.

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK="$DOTFILES_DIR/agents/.agents/.skill-lock.json"
SKILLS_DIR="$HOME/.agents/skills"

# "<source> <name>" per locked skill.
entries() { jq -r '.skills | to_entries[] | "\(.value.source) \(.key)"' "$LOCK"; }

install() {
  command -v npx >/dev/null || { echo "npx not found: install Node first" >&2; exit 1; }
  local src name
  while read -r src name; do
    echo "==> $name ($src)"
    npx -y skills add "$src" --skill "$name" -g -a claude-code -y
  done < <(entries)
}

check() {
  local src name missing=0
  while read -r src name; do
    if [[ ! -f "$SKILLS_DIR/$name/SKILL.md" ]]; then
      echo "missing: $name ($src)" >&2
      missing=1
    fi
  done < <(entries)
  return "$missing"
}

case "${1:-}" in
install) install ;;
check) check ;;
*) echo "usage: $0 install|check" >&2; exit 2 ;;
esac
