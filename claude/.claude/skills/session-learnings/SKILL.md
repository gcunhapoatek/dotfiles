---
name: session-learnings
description: Capture what was learned in the current session — corrections, validated approaches, missing context, and how well the skills you invoked performed — then propose durable updates to global CLAUDE.md, project CLAUDE.md, rules, hooks, project skills (including the ones used this session), or auto-memory. Runs only when the user types `/session-learnings`.
disable-model-invocation: true
---

# Session learnings

Goal: turn each session into a small, durable improvement to the setup. Every correction, every validated approach, every missing piece of context that cost tool calls is a signal. Capture it so the next session doesn't repeat the loss.

## When to run

Only when the user invokes `/session-learnings`, at session end or mid-session after a run of corrections.

If the transcript was cleared or compacted, say so and work only from what is still visible. Never reconstruct lessons from memory or guesswork.

## Inputs to scan

1. **Corrections.** Anything the user answered with "no", "don't", "stop", "actually", "wrong". Quote or paraphrase the exchange.
2. **Validated choices and surprising successes.** Non-obvious approaches the user confirmed ("yes exactly", "keep doing that") or accepted without pushback when another path was equally available, plus a tool, flag or workflow that worked unusually well.
3. **Repeated mistakes.** The same correction twice, or a mistake an existing rule or memory already covers.
4. **Missing context.** Facts that cost several tool calls to find and that one grep of the repo wouldn't answer: conventions, gotchas, non-obvious commands, env requirements.
5. **Skill-quality signals.** For each skill invoked this session: did it name a file, flag or API that has moved? lack a step you had to discover? trigger when it shouldn't, or fail to trigger when it should? contradict the live repo? Each is a fix to *that* skill.

## Where each learning goes

Each lesson gets exactly one destination: the narrowest scope that captures it. A rule in project `CLAUDE.md` is cheaper to maintain than a global one that doesn't always apply.

| Learning shape                                                  | Destination                                                                 |
| --------------------------------------------------------------- | --------------------------------------------------------------------------- |
| Personal preference, applies across all projects                | `~/.claude/CLAUDE.md` (one-line rule under the right section)               |
| Preference scoped to file types or paths                        | `~/.claude/rules/<topic>.md` (or `<project>/.claude/rules/` for project-only) with `paths:` frontmatter |
| "Always/never do X before Y" that instructions keep missing     | A PreToolUse hook (deny/ask) — CLAUDE.md can't enforce. Propose only, see Hooks below |
| Project convention, applies across sessions in this repo        | `<project>/CLAUDE.md` (append; respect existing structure)                  |
| Repeatable workflow for a tool used in this project             | `<project>/.claude/skills/<name>/SKILL.md` (new or extend)                  |
| A skill you *used* misled, lacked a step, or mis-triggered      | That skill's `SKILL.md`: fix the body, or tune `description` for trigger problems |
| Stable fact about project state, goals, or stakeholders         | Auto-memory, `metadata.type: project`                                       |
| Correction-shaped feedback on collaboration style               | Auto-memory, `metadata.type: feedback`                                      |
| Pointer to an external system (Linear, Slack channel, dashboard)| Auto-memory, `metadata.type: reference`                                     |
| User role / expertise detail                                    | Auto-memory, `metadata.type: user`                                          |
| One-shot trivia that won't recur                                | **Drop it.**                                                                |

Auto-memory lives in `~/.claude/projects/<project>/memory/`. Follow the format in the system prompt's auto-memory section, and match the frontmatter shape of an existing memory file there.

**Hooks.** Live `~/.claude/settings.json`, `statusline.sh` and `hooks/*` are blocked for edits by the `check_live_config` guard in `claude/.claude/hooks/pre-tool-use-fs.sh`, and the sandbox may block the tracked copies too. Draft the change against the dotfiles package copy and hand it to the user (or the `update-config` skill) to apply. Don't try to route around the block.

## Procedure

1. **Enumerate skills invoked.** List the `Skill` tool calls visible in the conversation. They are the only skills eligible for quality fixes. If unsure what was invoked (compaction drops earlier ones), ask. If none, skip input 5.
2. **Collect candidates.** One line each: `[scope] <lesson>`. Write no files yet.
3. **Reconcile with existing rules.** Check the target file (or `MEMORY.md` for auto-memory):
   - near-duplicate → update in place, or drop;
   - rule exists but was ignored → report "rule exists, not followed" and propose stronger wording or a hook, never a duplicate;
   - candidate contradicts an existing rule or memory → propose editing or removing the old entry, showing its text.
4. **Resolve targets.** `readlink -f` each destination to find the real source (see Source of truth below). For repo targets, run `git -C <repo> status --short` so you know what is already dirty.
5. **Present.** Show one table: `# | scope | lesson | destination | action (add/update/remove) | evidence`. Ask "Apply all / pick / skip?". Mark global `CLAUDE.md` and hook/settings items **confirm individually**: their blast radius is larger than a memory line. Zero candidates: say so in one line and write nothing. User declines: write nothing.
6. **Apply and confirm.**
   - `CLAUDE.md`: append under the most relevant existing section, one line, imperative.
   - Skills: extend the existing `SKILL.md` or create one with standard frontmatter. Fix stale bodies and tune `description` only for trigger problems.
   - Auto-memory: write the file, then add the `MEMORY.md` index line.
   - Report each write: where, and a one-line summary.
   - After editing a dotfiles package: list the changed files, run the repo's validation (for `claude/.claude/`: `scripts/check-claude-config.sh`, then `make check`), and note that new files need a re-stow. Offer a commit following the repo's conventions. Don't commit unless asked.

## Source of truth for edits

Edit the real file, not a symlink. Project skills live at `<project>/.claude/skills/<name>/SKILL.md`. Under `~/.claude/`, `CLAUDE.md`, hooks, `statusline.sh` and own skills are per-file symlinks into a dotfiles package: edit the package source. Skills symlinked into `~/.agents/skills/` are third-party and overwritten by `skills update`: don't edit them, put overrides in `CLAUDE.md`. Some skills are real directories (e.g. `~/.claude/skills/synced`): edit those in place.

## Rules of restraint

- Don't save what the repo answers in one grep (code patterns, file locations). Do save conventions, gotchas, and non-obvious commands that took several calls to find.
- Don't save ephemeral session details (todo state, today's PR list, what we did this hour).
- **No secrets or PII.** Never persist tokens, hostnames, emails, or work-specific identifiers; name the concept instead. Never write them to tracked files.
- Never apply without showing the list first, even for a "good" learning.
- Keep each appended rule to one line. If it needs more, it belongs in a skill, not `CLAUDE.md`.
- **Skill-quality fixes** apply only to skills invoked this session. New skills and workflow extensions are exempt. Verify against the live repo before writing: if the skill named something that "moved", confirm the new value by reading current code. One miss tunes; a pattern (same gap twice, or a clearly stale reference) rewrites. When unsure, propose a narrower note.

## Anti-examples (do not save)

- "User asked me to read settings.json today" — ephemeral.
- "The pre-tool-use.sh hook lives at ~/.claude/hooks/pre-tool-use.sh" — derivable from `ls`.
- "User likes when I do good work" — vacuous.
- "Don't break things" — not actionable.

## Good examples

- *Feedback memory:* "User prefers two-space indent inside Lua tables, not stylua's default tab. Why: matches existing nvim config style. How to apply: when editing under `nvim/.config/nvim/`."
- *Global CLAUDE.md rule:* "Quote the exact failing command and error output before proposing a fix."
- *Project CLAUDE.md rule:* "Hooks in `.claude/hooks/` must be `chmod +x` and use `${CLAUDE_PROJECT_DIR}` not absolute paths."
- *Project skill:* New `mcp-auth/SKILL.md` capturing the multi-step OAuth flow for a specific MCP server, after spending several tool calls figuring it out.
- *Skill-quality fix:* The `nvim-edit` skill pointed at `mason-lspconfig` 1.x setup, but the repo is on 2.x — confirmed by reading `lua/plugins/lsp.lua`, then corrected the skill's example. (Used the skill this session; verified against live code; clear stale reference.)
