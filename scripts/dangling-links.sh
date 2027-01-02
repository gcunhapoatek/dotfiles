#!/usr/bin/env bash
# dangling-links.sh check|prune — broken symlinks in the stow target that point
# into this repo, left behind when a tracked file is moved or removed: stow only
# visits directories a package still has. `check` lists them and fails; `prune`
# deletes them. Other broken links are never touched.
#
# Must stay bash 3.2 compatible: macOS /bin/bash is what `env bash` resolves to.

set -euo pipefail

mode="${1:-}"
if [[ "$mode" != check && "$mode" != prune ]]; then
  echo "usage: dangling-links.sh check|prune" >&2
  exit 2
fi

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

# normalize PATH — collapse "." and ".." in text: the target no longer exists,
# so nothing can resolve it on disk.
normalize() {
  local IFS=/ part out=""
  set -f
  for part in $1; do
    case "$part" in
    "" | .) ;;
    ..) out="${out%/*}" ;;
    *) out="$out/$part" ;;
    esac
  done
  set +f
  printf '%s' "$out"
}

# points_into_repo LINK
points_into_repo() {
  local target dir
  target="$(readlink "$1")"
  if [[ "$target" != /* ]]; then
    dir="$(cd "$(dirname "$1")" && pwd -P)"
    target="$dir/$target"
  fi
  [[ "$(normalize "$target")" == "$repo"/* ]]
}

# Only $HOME itself and the trees packages stow into: walking all of $HOME is
# slow and runs into macOS privacy prompts.
broken_links() {
  local dir
  find "$HOME" -maxdepth 1 -type l ! -exec test -e {} \; -print0 || true
  for dir in "$HOME/.config" "$HOME/.claude" "$HOME/.agents"; do
    [[ -d "$dir" ]] || continue
    # An unreadable subdirectory must not fail the whole scan.
    find "$dir" -type l ! -exec test -e {} \; -print0 2>/dev/null || true
  done
}

found=0
while IFS= read -r -d '' link; do
  points_into_repo "$link" || continue
  found=1
  if [[ "$mode" == prune ]]; then
    rm -- "$link"
    printf 'pruned %s\n' "$link"
  else
    printf 'dangling %s\n' "$link"
  fi
done < <(broken_links)

[[ "$mode" == prune || $found -eq 0 ]]
