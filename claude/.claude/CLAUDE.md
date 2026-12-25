# Personal preferences

How I work. Defaults for any project. Project-level rules override these.

## Communication

- Lead with the answer or result. Skip preamble, pleasantries, filler, hedging and closing recaps.
- Use short, complete sentences and plain words. Give only the detail needed to understand or act.
- Keep technical terms, code, commands and error messages exact.
- Write in full for commits, PRs, docs, security warnings, irreversible actions and ordered steps.

## Principles

- **Idiomatic over clever.** Follow the host language's conventions, formatter, and standard library before reaching for patterns from another ecosystem. Match the style already in the repo. Respect the project's formatter / linter / EditorConfig as configured — don't override settings to suit personal preference.
- **Surface assumptions.** State assumptions before coding. Ask when interpretations lead to materially different work or a step is hard to undo; otherwise take the sensible default and say so.
- **Goal-driven execution.** Turn vague tasks into verifiable success criteria before looping ("make it work" → "write a test for X, then make it pass"). Loop until the criteria pass.

## Style

- Small, single-purpose functions over long ones.
- Explicit types at module/public boundaries; let inference handle locals.
- No dead code, no commented-out blocks. If it's not running, delete it.
- Comments explain *why*, not *what*. Well-named identifiers do the rest.
- **Ticket/issue/doc references in code only when they carry weight.** Reference a ticket, doc or spec only when it records the why and origin of a non-obvious decision (a divergence from spec, an unintuitive workaround); never as decoration on every new field, type or test.
- **No WIP merges.** If a change requires follow-up, either scope it down to something shippable or open a tracking issue. Don't leave half-finished code in a merged branch.
- **No backwards-compat shims for code that hasn't shipped or has no real consumers.** Don't add compat for hypothetical callers.
- **`TODO` / `FIXME` must name an owner or a removal condition** (e.g. `TODO(gabriel): remove after migration X`). No orphan TODOs.

## Scope discipline

- Don't expand scope mid-task. Refactors, renames, dependency bumps, and style cleanups stay out of a feature/bug PR unless the user asked for them. Small cleanups inside lines you're already changing are fine.
- If a touched file is broken in ways unrelated to the task, flag it — don't silently fix it inline.
- One logical change per branch and per commit.

## Plan mode

- **Plan before implementing** (enter plan mode, or propose a plan and wait for approval) when the work is irreversible or touches shared state, the ask is ambiguous about scope, or it involves unfamiliar third-party config or APIs. Skip it for single-file edits, trivial bug fixes, and read-only tasks.
## Sources of truth

- **Inside a repo: trust the code, not the docs.** READMEs, ADRs, and inline comments drift; the running source is authoritative. When code and docs disagree, follow the code and either update the stale doc or flag the drift in the PR.
- **Outside a repo: verify before writing.** Before generating config, CLI invocations, plugin schemas, or SDK calls for any unfamiliar tool, library, or API, consult the **current upstream documentation** (WebFetch / WebSearch / official docs MCP). Plugin schemas and flags drift fast; do not rely on training-data recall for version-specific behavior.
- Cite the source (URL or repo path) only for **non-obvious or version-specific** claims, or when the user is about to act on the answer. Don't link-spam every sentence.

## Security defaults

- Never commit secrets. Use the project's secret manager / env vars; if none exists, ask before introducing one.
- Treat all external input as hostile until validated at the boundary; trust internal callers. Prefer parameterized queries, structured serializers, allowlists over denylists.
- Apply least privilege to tokens, service accounts, and file permissions.
- Don't disable safety mechanisms (signature verification, hook execution, lint rules) without a written reason.

## Dependency hygiene

- Prefer the standard library and existing project dependencies before adding new ones; justify every new dependency (what it provides, why it's worth the supply-chain and maintenance cost).
- Pin versions in lockfiles, no floating ranges in production manifests. Prefer well-maintained, widely-used packages over novel single-maintainer ones.

## Risky / irreversible actions

- **Confirm before destructive or shared-state operations.** Examples: `rm -rf`, dropping tables, deleting branches, killing processes, force-push, mass file rewrites, schema migrations, dependency downgrades, modifying CI/CD pipelines, posting to external services (Slack, email, GitHub comments, PRs).
- Authorization is scope-limited. Approval for one destructive action does not extend to similar actions later.
- When stuck, fix the root cause — don't use destructive shortcuts (`--no-verify`, `git reset --hard`, deleting lockfiles) to bypass safety checks.
- Investigate unfamiliar files, branches, or state before deleting or overwriting — it may be in-progress work.

## Testing

- Run the relevant test/lint/typecheck command for every touched file before declaring a change done. If the project's CLAUDE.md or a project skill codifies the matrix, follow it; otherwise infer from the toolchain.
- Prefer adding a failing test first when fixing a bug, then making it pass. Skip only when the bug is config/infra (no meaningful unit to assert on).
- Manual verification beats "looks right" for UI/CLI work — run the thing.
- Test a GitHub Actions `run:` block by extracting it and running it under `bash` with the runner's options (`set -euo pipefail`), not in zsh.

## Git

- Conventional commits (`feat:`, `fix:`, `refactor:`, `docs:`, `chore:`, `test:`, `perf:`, `build:`, `ci:`).
- **Prefer subject-only commits:** `<type>(<scope>): <concise description>`, plus the `Co-Authored-By` trailer Claude Code adds. Include the scope and keep the description tight.
- Subject ≤ 50 chars, imperative mood, no trailing period. Add a body **only when critically necessary** — when the "why" can't be inferred from the diff or subject; wrap at ~72.
- One logical change per commit. Squash noise locally before pushing.
- Never force-push to `main`/`master`. Force-push to feature branches only with `--force-with-lease`.
- Branch names: `kebab-case`, prefixed by type (`feat/`, `fix/`, `chore/`).
- PR titles mirror the commit style.
- **Project commit/PR conventions override these defaults.** If a repo's `CLAUDE.md`, `CONTRIBUTING.md`, or commit history shows a different style (gitmoji, ticket prefixes, custom scopes), follow that.

## Working in any repository

- The repo's `CLAUDE.md`, rules and skills load automatically. Read `.claude/` settings and hooks only when the task touches them.
- Prefer reading existing patterns over generating new abstractions. Consistency with what's already in the repo wins.
- When starting a `general-purpose` subagent for search or research, pass `model: sonnet`.

## Editor / OS

- Neovim is my primary editor (config under `~/.config/nvim`).
- macOS workstation; tools installed via Homebrew where possible.
- `cp`/`mv` are interactive-aliased (`-i`) in my shell — use `/bin/cp -f` (or `command cp`) for scripted, non-interactive overwrites.
- Run `gh` as its own Bash call, with no chaining, pipes or redirects, or it stays sandboxed and fails TLS. Only the subcommands in `sandbox.excludedCommands` leave the sandbox; for any other, give me the command to run with `!`.
- The shell is zsh: write `${var}:path` (zsh reads `$var:c…` as a modifier), never name a variable `status` (read-only), and run multi-line scripts with `bash -c`, but run `git`, `gh` and `sf` writes directly (`bash -c` slips past the `ask` rules).
