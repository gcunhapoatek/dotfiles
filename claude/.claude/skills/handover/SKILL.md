---
name: handover
description: Print a curated, ready-to-copy handover of the current session for pasting into a fresh session. Runs only when the user types `/handover`.
disable-model-invocation: true
---

# Session handover

Goal: print one Markdown block at session-pause time that the user copies into a fresh session to resume the work without re-reading the full transcript. Curated, structured, terse. Not a chat replay.

## When to run

Only when the user invokes `/handover`: a natural pause point (feature done, blocker hit, switching tasks), or context filling up.

- Run it before auto-compaction, since compaction is lossy and a handover is curated state. Hooks can't run `/handover` for you: watch the statusline and run it by the time the bar turns yellow (70%). The bar measures the full window, so compaction can fire before it looks full.
- If the transcript was cleared or compacted, say so in `Goal` and mark sections you can't fill `(lost to compaction)`. Never reconstruct.

## Output

- Run the procedure silently. The final message is the handover as a **single `~~~markdown` fenced block**, then the trailer line, nothing else. Tilde fence, not backticks, so code blocks inside the handover don't close it early.
- Trailer, exactly one line: `Copy it with /copy (pick the block) and paste it as the first message of the new session.`
- **Write no files.** The handover lives only in the reply.
- Size: target 40–80 lines, hard cap ~120. Trim `Files touched` first; never trim `Next concrete step` or `Don't redo`.

## Template

Use exactly these sections, in this order. Drop a section that would be empty — never write "N/A".

The receiving session never loads this skill, so the preamble line is how it learns to treat the paste. Keep it verbatim.

~~~markdown
# Handover — <ISO timestamp UTC>

> Handover from a previous session (snapshot as of the timestamp above). Read it fully before acting. Re-check `git status` and the branch first — state may have moved on. Start at "Next concrete step" if present, unless I say otherwise. Don't retry anything listed under "Don't redo".

cwd: <absolute path>
branch: <git branch, "detached @ <sha>", or "(no git)">
last commit: <short sha + subject, or "-">
repos: <other repos/worktrees touched, as `<path> @ <branch>`; omit the line if none>

## Goal
<One sentence. The original ask that drove this session.>

## State
- done: <what shipped / merged / verified>
  - <one sub-bullet per item when there are several>
- partial: <what's started but not finished — name the file and line if relevant>
- not started: <what was scoped but untouched>

## Decisions and why
- <decision> — <one-line rationale; mention rejected alternative if non-obvious>

## Files touched
- `<path>` — <one-line purpose>

## Running
- <background task or subagent, dev server and port, pending permission prompt, env var that matters (name, not value)>

## Pointers
- <plan file path, open task-list items, PR/issue URL, memory files relied on, key `file:line` anchors>

## Verify
- `<exact command>` — <what it proves, and its last known result>

## User preferences this session
- <process or style ask a fresh session won't know, e.g. "no commits until I say">

## Blockers / open questions
- <blocker or question; mark "(needs user)" if it needs the human>

## Next concrete step
<Exact command, file:line, or one-sentence action to resume at. The reader should be able to run this without thinking.>

## Don't redo
- <dead end already explored — approach + why it failed>
~~~

## Rules of restraint

- **Curate, do not transcribe.** No chat replay. No verbatim code or diff dumps (git diff has those).
- **Specifics over generalities.** Prefer `src/auth/login.ts:42 — token expiry check off by one` over `auth bug`.
- **One line per bullet.** `State` items may nest one-line sub-bullets. If a thought needs a paragraph, it belongs in a code comment or an issue, not the handover.
- **Capture failed paths.** "Don't redo" is the most valuable section — it prevents the next session from re-running the same dead ends. Always give the reason it failed.
- **Unknowns.** Write what is known and mark the rest `(unknown)`. Don't ask the user: they invoked this expecting the handover.
- **No secrets.** The handover gets pasted around. Never copy tokens, keys, passwords, connection strings, `.env` contents or work hostnames from the transcript, `git status` or diffs. Write `<redacted: what it was>`, and name `.env`-like files by path only. Scan the finished block before printing.

## Procedure

1. Collect the header: `pwd` and `date -u +%Y-%m-%dT%H:%M:%SZ`. Then git:
   - `git rev-parse --git-dir` fails → `branch: (no git)`, `last commit: -`, and skip step 2.
   - Branch: `git symbolic-ref --short HEAD`. On a detached HEAD it fails; write `detached @ <git rev-parse --short HEAD>`.
   - Last commit: `git log -1 --format='%h %s'`. It fails in a repo with no commits; write `-`.
2. Collect touched files: `git status --short` for uncommitted work, plus `git diff --stat <sha>..HEAD` for work committed this session. `<sha>` is the parent of this session's first commit: take it from the commits made in the conversation, or from the `Recent commits` in the gitStatus snapshot at the top of the context. If that commit is the root commit, use the empty tree `4b825dc642cb6eb9a060e54bf8d69288fbee4904`. If neither source survives (e.g. after compaction), run `git log --oneline -20` and pick this session's commits by subject. Skip the diff if nothing was committed. Repeat for each other repo or worktree touched and list them under `repos:`.
3. Collect from the conversation: goal, state, decisions, running state, pointers, verify commands, user preferences, blockers, next step, dead ends.
4. Print the block in one shot, per **Output**. Do not loop on the user for approvals.

## Anti-examples (do not write)

- "Worked on the auth flow for a while." — vague, no resume value.
- "User asked about X then we discussed Y." — chat replay.
- "TODO: finish the thing." — no path, no condition.
- "Everything is fine." — say nothing instead.
- A pasted diff, or `GITHUB_TOKEN=ghp_…` — secret or code dump; name the concept instead.
- "Don't redo: tried the retry wrapper." — no reason it failed, so the next session can't judge whether to retry.
