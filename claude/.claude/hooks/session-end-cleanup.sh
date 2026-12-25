#!/usr/bin/env bash
# Global SessionEnd hook. Removes the per-session git cache that statusline.sh
# leaves in $TMPDIR (claude-statusline-git-<session_id>, plus any interrupted
# `.<pid>` temp file), then sweeps caches older than a day left by sessions
# that crashed before this hook ran. Everything else under ~/.claude is pruned
# by the built-in `cleanupPeriodDays` (settings.json).
# Best-effort: failures swallowed so they never block session teardown.

set -uo pipefail

cache_dir="${TMPDIR:-/tmp}"
sid="$(jq -r '.session_id // empty' 2>/dev/null)"

# session_id becomes part of a path: accept only the characters ids are made of.
if [[ "$sid" =~ ^[A-Za-z0-9_-]+$ ]]; then
  rm -f "$cache_dir/claude-statusline-git-$sid" "$cache_dir/claude-statusline-git-$sid".* 2>/dev/null
fi

# The slash makes `find` follow a symlinked directory, such as macOS /tmp.
find "$cache_dir/" -maxdepth 1 -name 'claude-statusline-git-*' -mtime +1 -delete 2>/dev/null

exit 0
