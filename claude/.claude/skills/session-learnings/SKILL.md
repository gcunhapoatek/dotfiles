---
name: session-learnings
description: Capture what was learned in the current session — corrections, validated approaches, missing context, and how well the skills you invoked performed — then propose durable updates to CLAUDE.md, rules, permissions, hooks, skills, subagents or auto-memory. Runs only when the user types `/session-learnings`.
disable-model-invocation: true
allowed-tools: Bash(readlink -f *)
---

# Session learnings

Goal: turn each session into a small, durable improvement to the setup. Every correction, every validated approach, every missing piece of context that cost tool calls is a signal. Capture it so the next session doesn't repeat the loss.

## When to run

Only when the user invokes `/session-learnings`, at session end or mid-session after a run of corrections.

If the transcript was cleared, say so and work only from what is still visible. After compaction, use the summary and the re-attached skills as sources and call the skill list partial: only the most recent skills are re-attached (first 5,000 tokens each, 25,000 in total), so older ones can be missing. Never reconstruct lessons from guesswork.

## Inputs to scan

1. **Corrections.** Anything the user answered with "no", "don't", "stop", "actually", "wrong". Quote or paraphrase the exchange.
2. **Validated choices and surprising successes.** Non-obvious approaches the user confirmed ("yes exactly", "keep doing that") or accepted without pushback when another path was equally available, plus a tool, flag or workflow that worked unusually well.
3. **Repeated mistakes.** The same correction twice, or a mistake an existing rule or memory already covers.
4. **Missing context.** Facts that cost several tool calls to find and that one grep of the repo wouldn't answer: conventions, gotchas, non-obvious commands, env requirements.
5. **Skill-quality signals.** For each skill used this session: did it name a file, flag or API that has moved? lack a step you had to discover? trigger when it shouldn't, or fail to trigger when it should? contradict the live repo? Each is a fix to *that* skill.

## Where each learning goes

Each lesson gets exactly one destination: the narrowest scope that captures it. A rule in project `CLAUDE.md` is cheaper to maintain than a global one that doesn't always apply.

| Learning shape | Destination |
| --- | --- |
| Personal preference, applies across all projects | `~/.claude/CLAUDE.md` (one line under the right section) |
| Preference scoped to file types or paths | `~/.claude/rules/<topic>.md`, or `<project>/.claude/rules/` for project-only, with `paths:` frontmatter. Global patterns resolve against the session's working directory: use `**/*.lua`, not a repo-specific path |
| "Never run X" / "ask before X", expressible as a command or path pattern | `permissions.deny` / `ask` rule in `~/.claude/settings.json`, or `<project>/.claude/settings.json` for project-only. Propose first, see Hooks and settings |
| Enforcement that needs logic a permission rule can't express | PreToolUse hook. Propose first, see Hooks and settings |
| Project convention, applies across sessions in this repo | `<project>/CLAUDE.md` (append; respect existing structure) |
| Repeatable workflow for a tool used in this project | `<project>/.claude/skills/<name>/SKILL.md` (new or extend) |
| Repeatable workflow useful in every project | New global skill, `~/.claude/skills/<name>/SKILL.md` |
| A skill of the user's own that you *used* misled, lacked a step, or mis-triggered | That skill's `SKILL.md` (see Source of truth) |
| A subagent used this session misbehaved | Its file in `<project>/.claude/agents/` or `~/.claude/agents/` |
| Stable fact about project state, goals, or stakeholders | Auto-memory, type `project` |
| Correction-shaped feedback on collaboration style | Auto-memory, type `feedback` |
| Pointer to an external system (Linear, Slack channel, dashboard) | Auto-memory, type `reference` |
| User role / expertise detail | Auto-memory, type `user` |
| One-shot trivia that won't recur | **Drop it.** |

These are the paths Claude Code reads; resolve symlinks before editing (step 4). If `CLAUDE_CONFIG_DIR` is set, use it instead of `~/.claude`.

**Auto-memory** lives in the directory named in the system prompt (`autoMemoryDirectory` can move it). Follow the format given there and match an existing memory file. Only the first 200 lines or 25KB of `MEMORY.md` load: check its size before adding a line, and propose pruning when close. If auto-memory is off (no directory in the system prompt), say so and offer `CLAUDE.md` or drop the item.

**Hooks and settings.** Claude Code reloads most settings and hook edits in the running session, so treat every edit as live. Show the proposed diff in the reply and edit only after the user approves that item. If a write is denied, stop, print the diff and let the user apply it. Don't retry another way.

## Procedure

1. **Enumerate what was used.** `Skill` tool calls, skills the user typed as `/name`, and subagents. Only these are eligible for quality fixes. If the list may be partial, say so and ask. If none, skip input 5.
2. **Collect candidates.** One line each: `[scope] <lesson>`. Write no files yet.
3. **Reconcile with existing rules.** Check the target file (or `MEMORY.md` for auto-memory):
   - near-duplicate → update in place, or drop;
   - rule exists but was ignored → report "rule exists, not followed" and propose stronger wording, a permission rule or a hook, never a duplicate;
   - candidate contradicts an existing rule or memory → propose editing or removing the old entry, showing its text.
4. **Resolve targets.**
   - `readlink -f` each existing destination and edit the file it resolves to.
   - New global file: create it under `~/.claude/`. If its sibling files are symlinks into a repo (dotfiles managed by stow, chezmoi or similar), create it in that repo instead.
   - Target in a git repo: run `git -C <repo> status --short` so you know what is already dirty. For a new file, also check that git doesn't ignore it (`git -C <repo> check-ignore <path>`).
   - If the working directory is the repo that holds the global config, keep its global `CLAUDE.md` and its project `CLAUDE.md` apart.
5. **Present.** Show one table: `# | scope | lesson | destination | action (add/update/remove) | evidence`. Ask "Apply all / pick / skip?". "Apply all" covers everything except global `CLAUDE.md`, settings and hook rows, which are always confirmed one by one: their blast radius is larger. Zero candidates: say so in one line and write nothing. User declines: write nothing.
6. **Apply and confirm.**
   - `CLAUDE.md`: check length first (the docs target under 200 lines); if close, propose a trim or a path-scoped rule. Append under the most relevant section, one line, imperative.
   - Rules: add `paths:` frontmatter. Subagents: edit the existing definition.
   - Skills: extend the existing `SKILL.md` or create one with standard frontmatter. Tune `description` only for trigger problems.
   - Auto-memory: write the file, then add the `MEMORY.md` index line.
   - Report each write: where, and a one-line summary.
   - When an edited file lives in a repo, read that repo's `CLAUDE.md` or README, run the checks it documents, and list the changed files. If new files need a link or apply step, give the user that command.
   - Offer a commit following the repo's conventions. Don't commit unless asked.

## Source of truth for skills

The first matching row wins. If a skill's origin is unclear (e.g. installed by hand from someone's repo), ask before editing.

| Skill | Edit? |
| --- | --- |
| Project's own, `<project>/.claude/skills/` | Yes, unless a tool generates it |
| Listed in `~/.agents/.skill-lock.json`, or resolves into `~/.agents/skills/` | No, updates overwrite it |
| Under `~/.claude/skills/synced/`, from a plugin (`name:skill`), or built in | No |
| Any other skill in `~/.claude/skills/` | Yes, at the file `readlink -f` returns; if no repo tracks it, say so |

For every "No": put an override in `CLAUDE.md` or suggest reporting it upstream.

## Rules of restraint

- Don't save what the repo answers in one grep (code patterns, file locations). Do save conventions, gotchas, and non-obvious commands that took several calls to find.
- Don't save ephemeral session details (todo state, today's PR list, what we did this hour).
- **No secrets or PII.** Never persist tokens, hostnames, emails, or work-specific identifiers; name the concept instead.
- Never apply without showing the list first, even for a "good" learning.
- Keep each appended rule to one line. If it needs more, it belongs in a skill, not `CLAUDE.md`.
- **Skill-quality fixes** apply only to skills used this session. Creating a skill, or adding a new workflow to an existing one, is allowed; correcting an unused one isn't. Verify against the live repo first: if the skill named something that "moved", confirm the new value by reading current code. One miss tunes; a pattern (same gap twice, or a clearly stale reference) rewrites. When unsure, propose a narrower note.

## Anti-examples (do not save)

- "User asked me to read settings.json today" — ephemeral.
- "The pre-tool-use.sh hook lives at ~/.claude/hooks/pre-tool-use.sh" — derivable from `ls`.
- "User likes when I do good work" — vacuous.
- "Don't break things" — not actionable.

## Good examples

Illustrative: the skills and files named here may not exist.

- *Feedback memory:* "User wants review findings before any edits. Why: they choose which fixes to apply. How to apply: when asked to review, report and wait."
- *Global CLAUDE.md rule:* "Quote the exact failing command and error output before proposing a fix."
- *Project CLAUDE.md rule:* "Hooks in `.claude/hooks/` must be `chmod +x` and use `${CLAUDE_PROJECT_DIR}` not absolute paths."
- *Project skill:* New `mcp-auth/SKILL.md` capturing the multi-step OAuth flow for a specific MCP server, after spending several tool calls figuring it out.
- *Skill-quality fix:* The `deploy` skill named a script that had been renamed — confirmed by reading the repo, then corrected the skill. (Used the skill this session; verified against live code; clear stale reference.)
