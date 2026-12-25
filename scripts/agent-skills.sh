#!/usr/bin/env bash
# Third-party agent skills recorded in the tracked global skills lock
# (agents/.agents/.skill-lock.json, stowed to ~/.agents/.skill-lock.json).
#   install  add every locked skill globally for Claude Code
#   update   update installed skills and the lock (commit the lock diff)
#   check    fail if a locked skill isn't installed in ~/.claude/skills/
# The skills CLI only restores project locks (`skills install`), not the
# global one, so this replays `skills add` per entry.
#
# The CLI version is pinned so every machine runs the same one; bump it
# deliberately. The skills themselves are not pinned: `skills add` installs each
# source's latest, and the lock only records what was installed.

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK="$DOTFILES_DIR/agents/.agents/.skill-lock.json"
SKILLS_CLI="skills@1.10.1"
SKILLS_DIR="$HOME/.claude/skills"

# "<source> <name>" per locked skill.
entries() { jq -r '.skills | to_entries[] | "\(.value.source) \(.key)"' "$LOCK"; }

# Read the lock into ENTRIES up front. A failure inside `done < <(entries)` is
# invisible to set -e, so a missing jq or bad lock would look like "no skills".
load_entries() {
  command -v jq >/dev/null || { echo "jq not found: brew install jq" >&2; exit 1; }
  [[ -r "$LOCK" ]] || { echo "skills lock not readable: $LOCK" >&2; exit 1; }
  ENTRIES="$(entries)"
}

require_npx() {
  command -v npx >/dev/null || { echo "npx not found: install Node first" >&2; exit 1; }
}

install() {
  require_npx
  load_entries
  local src name
  while read -r src name; do
    [[ -n "$name" ]] || continue
    echo "==> $name ($src)"
    npx -y "$SKILLS_CLI" add "$src" --skill "$name" -g -a claude-code -y </dev/null
  done <<<"$ENTRIES"
}

update() {
  require_npx
  npx -y "$SKILLS_CLI" update -g
}

check() {
  load_entries
  local src name missing=0
  while read -r src name; do
    [[ -n "$name" ]] || continue
    if [[ ! -f "$SKILLS_DIR/$name/SKILL.md" ]]; then
      echo "missing: $name ($src)" >&2
      missing=1
    fi
  done <<<"$ENTRIES"
  return "$missing"
}

case "${1:-}" in
install) install ;;
update) update ;;
check) check ;;
*) echo "usage: $0 install|update|check" >&2; exit 2 ;;
esac
