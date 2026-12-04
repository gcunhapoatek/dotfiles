#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Slack MCP write tools).
# Policy: every Slack message MUST go out as a draft — direct send and
# schedule are hard-blocked. Anything else that writes to Slack (drafts,
# canvases, reactions) returns "ask" so the user sees the normal permission
# prompt; drafts also get a reminder to run the no-ai-slop skill first, plus
# the Slack-specific rules that skill doesn't cover (register, links).
#
# Output schema (PreToolUse): permissionDecision "deny"|"ask"|"allow" +
# permissionDecisionReason / additionalContext.

set -euo pipefail

payload="$(cat)"
tool="$(printf '%s' "$payload" | jq -r '.tool_name // empty')"

decide() {
  jq -nc --arg d "$1" --arg r "$2" --arg ctx "${3:-}" \
    '{hookSpecificOutput:({hookEventName:"PreToolUse", permissionDecision:$d, permissionDecisionReason:$r}
      + (if $ctx == "" then {} else {additionalContext:$ctx} end))}'
  exit 0
}

case "$tool" in
*slack_send_message | *slack_schedule_message)
  decide deny "Blocked: Slack messages must always go out as a draft. Use mcp__claude_ai_Slack__slack_send_message_draft instead of ${tool} — never send or schedule directly. The user reviews and sends the draft themselves."
  ;;
*slack_send_message_draft)
  decide ask "Slack draft — review before it lands in your drafts." \
    "Outbound Slack draft via ${tool}. Run the no-ai-slop skill (edit mode) on the message body first. Match the register to the reader: teammate = casual and direct, no preamble; manager/leadership = outcome or ask in the first line, a few sentences. Hyperlink every ticket, PR, or doc you mention ([WIL-123](url)), never a bare key or URL. Draft only; the user reviews and sends it."
  ;;
*slack_create_canvas | *slack_update_canvas | *slack_add_reaction)
  decide ask "${tool##*__} writes to Slack and is visible to others — confirm."
  ;;
*)
  exit 0
  ;;
esac
