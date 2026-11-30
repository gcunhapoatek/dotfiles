#!/usr/bin/env bash
# Global SessionEnd hook. Prunes the Claude Code storage that the built-in
# `cleanupPeriodDays` (settings.json) does not cover. The built-in cleanup
# already handles file-history, backups, paste-cache, shell-snapshots, tasks,
# plans, debug logs and transcripts. This hook prunes
# ~/.claude/telemetry/* older than 7 days.
# Best-effort: failures swallowed so they never block session teardown.

set -uo pipefail

if [[ -d "$HOME/.claude/telemetry" ]]; then
  find "$HOME/.claude/telemetry" -mindepth 1 -maxdepth 1 -mtime +7 -exec rm -rf {} + 2>/dev/null || true
fi

exit 0
