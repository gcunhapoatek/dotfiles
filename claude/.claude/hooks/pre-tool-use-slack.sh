#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Slack MCP write tools).
# Policy: every Slack message MUST go out as a draft — direct send and
# schedule are hard-blocked. Drafts, canvases and reactions return "ask" so the
# user sees the normal prompt.
#
# Output schema (PreToolUse): permissionDecision "deny"|"ask"|"allow" +
# permissionDecisionReason.

set -euo pipefail
# Only exit 2 blocks. Map any internal failure (bad payload, missing jq, a
# crashed helper) to it so the call fails closed even without onFailure.
trap 'echo "pre-tool-use-slack.sh: internal error, failing closed" >&2; exit 2' ERR

payload="$(cat)"
tool="$(printf '%s' "$payload" | jq -r '.tool_name // empty')"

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
  decide ask "Slack draft — review before it lands in your drafts."
  ;;
*slack_create_canvas | *slack_update_canvas | *slack_add_reaction)
  decide ask "${tool##*__} writes to Slack and is visible to others — confirm."
  ;;
*)
  exit 0
  ;;
esac
