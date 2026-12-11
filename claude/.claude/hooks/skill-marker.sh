#!/usr/bin/env bash
# Global hook on PreToolUse (matcher: Skill) and UserPromptExpansion (matcher:
# no-ai-slop). Records that the no-ai-slop skill loaded in this session, so
# pre-tool-use-slack.sh lets Slack drafts through. Claude calling the skill
# arrives as PreToolUse; me typing /no-ai-slop arrives as UserPromptExpansion
# and skips PreToolUse. Never blocks: always exits 0 with no output.

set -uo pipefail

payload="$(cat)"
event="$(printf '%s' "$payload" | jq -r '.hook_event_name // empty')"
session="$(printf '%s' "$payload" | jq -r '.session_id // empty')"
[[ -n "$session" ]] || exit 0

case "$event" in
UserPromptExpansion) ;; # the matcher already narrowed it to no-ai-slop
PreToolUse)
  skill="$(printf '%s' "$payload" | jq -r '.tool_input.skill // empty')"
  [[ "$skill" == no-ai-slop || "$skill" == *:no-ai-slop ]] || exit 0
  ;;
*) exit 0 ;;
esac

dir="${XDG_CACHE_HOME:-$HOME/.cache}/claude-hooks/no-ai-slop"
mkdir -p "$dir" && touch "$dir/$session"
exit 0
