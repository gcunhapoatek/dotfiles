---
name: handover
description: Print a curated, ready-to-copy handover of the current session so it can be pasted into a fresh session to resume without quality loss. Trigger when the user types `/handover`, "handover", "write handover", "context filling up — handover". Prefer running this before context compaction starts; compaction is lossy summarization, handover is curated state.
disable-model-invocation: true
---

# Session handover

Goal: print one Markdown block at session-pause time that the user copies into a fresh session to resume the work without re-reading the full transcript. Curated, structured, terse. Not a chat replay.

## When to run

- User invokes `/handover` or asks to "write a handover".
- Context filling up — run before auto-compaction kicks in, since compaction is lossy (no hook can trigger this for you; watch the statusline and run `/handover` manually).
- Natural pause point in a long session (feature done, blocker hit, switching tasks).

## Output

- Print the handover as a **single `~~~markdown` fenced block** in the reply. Tilde fence, not backticks, so code blocks inside the handover don't close it early.
- Nothing before the block. After it, exactly one line:
  `Copy it with /copy and paste it as the first message of the new session.`
- **Write no files.** The handover lives only in the reply.

## Template

Use exactly these sections, in this order. Drop a section that would be empty — never write "N/A".

The receiving session never loads this skill, so the preamble line is how it learns to treat the paste. Keep it verbatim.

~~~markdown
# Handover — <ISO timestamp UTC>

> Handover from a previous session (snapshot as of the timestamp above). Read it fully before acting. Re-check `git status` and the branch first — state may have moved on. Start at "Next concrete step" unless I say otherwise. Don't retry anything under "Don't redo".

cwd: <absolute path>
branch: <git branch or "(no git)">
last commit: <short sha + subject, or "-">

## Goal
<One sentence. The original ask that drove this session.>

## State
- done: <what shipped / merged / verified>
- partial: <what's started but not finished — name the file and line if relevant>
- not started: <what was scoped but untouched>

## Decisions and why
- <decision> — <one-line rationale; mention rejected alternative if non-obvious>

## Files touched
- `<path>` — <one-line purpose>

## Blockers / open questions
- <blocker or question; mark "(needs user)" if it needs the human>

## Next concrete step
<Exact command, file:line, or one-sentence action to resume at. The reader should be able to run this without thinking.>

## Don't redo
- <dead ends already explored — approach + why it failed>
~~~

## Rules of restraint

- **Curate, do not transcribe.** No chat replay. No verbatim code dumps (git diff has those).
- **Specifics over generalities.** Prefer `src/auth/login.ts:42 — token expiry check off by one` over `auth bug`.
- **One line per bullet.** Under `State`, nest one bullet per item beneath `done` / `partial` / `not started` when there are several. If a thought needs a paragraph, it belongs in a code comment or an issue, not the handover.
- **Capture failed paths.** "Don't redo" is the most valuable section — it prevents the next session from re-running the same dead ends.
- **No secrets.** The handover gets pasted around. If a path or value would be sensitive, name the concept, not the value.

## Procedure

1. Collect the header: `pwd`, `git rev-parse --abbrev-ref HEAD`, `git log -1 --format='%h %s'`, and `date -u +%Y-%m-%dT%H:%M:%SZ`.
2. Collect touched files: `git status --short` for uncommitted work, plus `git diff --stat <sha>..HEAD` for work committed this session. `<sha>` is the parent of this session's first commit: take it from the commits made in the conversation, or from the `Recent commits` in the gitStatus snapshot at the top of the context. If neither survives (e.g. after compaction), run `git log --oneline -20` and pick this session's commits by subject. Skip the diff if nothing was committed.
3. Collect from the conversation: goal, state, decisions, blockers, next step, dead ends.
4. Print the block in one shot, per **Output**. Do not loop on the user for approvals — the user invoked this expecting the handover.

## Anti-examples (do not write)

- "Worked on the auth flow for a while." — vague, no resume value.
- "User asked about X then we discussed Y." — chat replay.
- "TODO: finish the thing." — no path, no condition.
- "Everything is fine." — say nothing instead.
