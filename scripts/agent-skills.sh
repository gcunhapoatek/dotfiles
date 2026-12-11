#!/usr/bin/env bash
# Third-party agent skills listed in scripts/agent-skills.txt.
#   install  add each one globally for Claude Code via the `skills` CLI
#   check    fail if the manifest and the global lock disagree
# The skills CLI has no restore-from-global-lock command, hence the manifest.

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$DOTFILES_DIR/scripts/agent-skills.txt"
LOCK="$HOME/.agents/.skill-lock.json"

entries() { grep -Ev '^[[:space:]]*(#|$)' "$MANIFEST"; }

install() {
  command -v npx >/dev/null || { echo "npx not found: install Node first" >&2; exit 1; }
  local src name
  while read -r src name; do
    echo "==> $name ($src)"
    npx -y skills add "$src" --skill "$name" -g -a claude-code -y
  done < <(entries)
}

check() {
  [[ -f "$LOCK" ]] || { echo "no global skills lock at $LOCK" >&2; exit 1; }
  local want have
  want="$(entries | awk '{print $2}' | sort)"
  have="$(jq -r '.skills | keys[]' "$LOCK" | sort)"
  if [[ "$want" != "$have" ]]; then
    echo "manifest vs installed (< manifest only, > installed only):" >&2
    diff <(printf '%s\n' "$want") <(printf '%s\n' "$have") | grep '^[<>]' >&2 || true
    exit 1
  fi
}

case "${1:-}" in
install) install ;;
check) check ;;
*) echo "usage: $0 install|check" >&2; exit 2 ;;
esac
