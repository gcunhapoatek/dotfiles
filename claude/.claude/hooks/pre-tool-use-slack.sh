#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Slack MCP write tools).
# Policy: every Slack message MUST go out as a draft — direct send and
# schedule are hard-blocked. A draft is denied until the no-ai-slop skill has
# loaded this session (skill-marker.sh drops the marker), then returns "ask".
# Canvases and reactions return "ask" so the user sees the normal prompt.
#
# The no-ai-slop requirement is a deny, not additionalContext: PreToolUse
# additionalContext reaches Claude next to the tool result, i.e. after the
# draft already exists, while a deny reason reaches Claude before it retries.
# Drafting rules (register, links) live in CLAUDE.md "Writing for humans".
#
# Output schema (PreToolUse): permissionDecision "deny"|"ask"|"allow" +
# permissionDecisionReason.

set -euo pipefail

payload="$(cat)"
tool="$(printf '%s' "$payload" | jq -r '.tool_name // empty')"
session="$(printf '%s' "$payload" | jq -r '.session_id // empty')"

decide() {
  jq -nc --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse", permissionDecision:$d, permissionDecisionReason:$r}}'
  exit 0
}

case "$tool" in
*slack_send_message | *slack_schedule_message)
  decide deny "Blocked: Slack messages must always go out as a draft. Use mcp__claude_ai_Slack__slack_send_message_draft instead of ${tool} — never send or schedule directly. The user reviews and sends the draft themselves."
  ;;
*slack_send_message_draft)
  marker="${XDG_CACHE_HOME:-$HOME/.cache}/claude-hooks/no-ai-slop/${session}"
  if [[ -z "$session" || ! -e "$marker" ]]; then
    decide deny "Invoke the no-ai-slop skill first, rewrite the message body with it as a silent self-edit (CLAUDE.md \"Writing for humans\": register, hyperlinked tickets/PRs/docs), then call ${tool} again."
  fi
  decide ask "Slack draft — review before it lands in your drafts."
  ;;
*slack_create_canvas | *slack_update_canvas | *slack_add_reaction)
  decide ask "${tool##*__} writes to Slack and is visible to others — confirm."
  ;;
*)
  exit 0
  ;;
esac
