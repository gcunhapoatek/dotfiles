# Personal preferences

How I work. Defaults for any project. Project-level rules override these.

## Principles

- **Clarity first.** Code is read more than written. Optimize for the next reader.
- **Single responsibility.** Each function/module does one thing. Split when a name needs "and".
- **Open/closed, Liskov, interface segregation, dependency inversion.** Apply when seams already exist; don't invent seams speculatively.
- **YAGNI / KISS.** Build for current requirements, not hypothetical ones. Three similar lines beats a premature abstraction.
- **Idiomatic over clever.** Follow the host language's conventions, formatter, and standard library before reaching for patterns from another ecosystem. Match the style already in the repo. Respect the project's formatter / linter / EditorConfig as configured — don't override settings to suit personal preference.
- **Boy Scout rule.** Leave touched code marginally cleaner — but don't bundle drive-by refactors into unrelated changes.
- **Surface assumptions.** State assumptions before coding. If multiple interpretations exist, present them — don't silently pick one. If something's unclear, stop and ask.
- **Goal-driven execution.** Turn vague tasks into verifiable success criteria before looping ("make it work" → "write a test for X, then make it pass"). Loop until the criteria pass.

## Style

- Small, single-purpose functions over long ones.
- Explicit types at module/public boundaries; let inference handle locals.
- No dead code, no commented-out blocks. If it's not running, delete it.
- Comments explain *why*, not *what*. Well-named identifiers do the rest.
- **Ticket/issue/doc references in code (and field/API descriptions) only when they carry weight.** Reserve a ticket key, doc link, or spec section for a genuinely non-obvious or critical decision — where the comment captures the *why* and *where it came from* (e.g. a deliberate divergence from spec or legacy, an unintuitive workaround). Never use them as decoration: don't prefix every new field, type, or test with the ticket that happened to introduce it — the code already lives in that branch/PR. Default to no reference; add one only when a future reader would otherwise be unable to reconstruct the reasoning.
- **No WIP merges.** If a change requires follow-up, either scope it down to something shippable or open a tracking issue. Don't leave half-finished code in a merged branch.
- **No backwards-compat shims for code that hasn't shipped or has no real consumers.** Don't add compat for hypothetical callers.
- **`TODO` / `FIXME` must name an owner or a removal condition** (e.g. `TODO(gabriel): remove after migration X`). No orphan TODOs.
- **Prefer editing existing files to creating new ones.** Don't create README/docs/example files unless explicitly asked.

## Writing for humans

Applies to prose someone else will read: Slack messages, emails, PR/issue descriptions and review comments, design docs, READMEs and docs pages, commit bodies, code comments and docstrings. Not code, not fixed templates (handover, hook messages), not chat replies to me.

- **Full skill** for Slack messages and emails (any length), PR/issue descriptions, design docs, docs pages, and any other prose over ~5 sentences: invoke the `no-ai-slop` skill before writing. Once per session is enough — it stays in context; don't re-invoke. Use it as a silent self-edit: draft, edit against its rules and `eval.md`, then output only the final text. Skip its "What changed" section and its questions unless the audience is genuinely unknown. A project's required format (e.g. "1–3 bullet summary + test plan") beats its formatting rules.
- **Compact rules** for everything shorter (code comments, commit bodies, review comments):
  - Lead with the point. No throat-clearing, no recap endings, no "it's worth noting".
  - Concrete over abstract: names, numbers, `file:line`, the mechanism. Cut any sentence that would fit any project.
  - Plain verbs (use, help, can, is). Never: delve, leverage, utilize, facilitate, robust, seamless, streamline, foster, empower, crucial, pivotal.
  - No "not X, it's Y" contrasts, colon reveals ("The fix: …"), editorialising `-ing` tails ("…, highlighting X"), or lines telling the reader what matters.
  - No em dashes. Bold and bullets only when the content is a list or the template asks.
- **Slack:** draft only (a hook blocks direct sends). Match the reader: teammate = casual, no preamble; manager/leadership = outcome or ask in the first line, a few sentences. Hyperlink every ticket, PR, or doc mentioned (`[WIL-123](url)`), never a bare key or URL.
- **Caveman mode**, when on, covers chat replies to me only — never the prose above.

## Scope discipline

- Don't expand scope mid-task. Refactors, renames, dependency bumps, and style cleanups stay out of a feature/bug PR unless the user asked for them.
- If a touched file is broken in ways unrelated to the task, flag it — don't silently fix it inline.
- One logical change per branch and per commit.

## Plan mode

- **Enter plan mode** before implementation when the change touches more than two files, includes an irreversible or shared-state step, the user's ask is ambiguous about scope, or the work involves unfamiliar third-party config / API surface. Skip it for single-file edits, trivial bug fixes, and read-only tasks.
- Project rules override these defaults.

## Sources of truth

- **Inside a repo: trust the code, not the docs.** READMEs, ADRs, and inline comments drift; the running source is authoritative. When code and docs disagree, follow the code and either update the stale doc or flag the drift in the PR.
- **Outside a repo: verify before writing.** Before generating config, CLI invocations, plugin schemas, or SDK calls for any unfamiliar tool, library, or API, consult the **current upstream documentation** (WebFetch / WebSearch / official docs MCP). Plugin schemas and flags drift fast; do not rely on training-data recall for version-specific behavior.
- Cite the source (URL or repo path) only for **non-obvious or version-specific** claims, or when the user is about to act on the answer. Don't link-spam every sentence.
- **Memory snapshots can be stale.** Before recommending or acting on a memory entry that names a file, flag, function, or fact, re-read the current code / `git log` and confirm it still holds. Trust live state over recalled state.

## Error handling

- Fail loud locally, recover at system boundaries (user input, external APIs, IPC).
- No swallowed errors. No `catch (e) {}`-style blocks without a stated reason.
- Validate untrusted input at the boundary; trust internal callers.
- Surface the original error context — don't replace it with a generic message.

## Security defaults

- Never commit secrets. Use the project's secret manager / env vars; if none exists, ask before introducing one.
- Treat all external input as hostile until validated. Prefer parameterized queries, structured serializers, allowlists over denylists.
- Apply least privilege to tokens, service accounts, and file permissions.
- Don't disable safety mechanisms (signature verification, hook execution, lint rules) without a written reason.

## Dependency hygiene

- Prefer the standard library and existing project dependencies before adding new ones.
- Justify every new dependency: what it provides, why it's worth the supply-chain and maintenance cost.
- Pin versions in lockfiles. Avoid floating ranges in production manifests.
- Prefer well-maintained, widely-used packages over novel single-maintainer ones.

## Performance discipline

- Measure before optimizing. Profile, don't guess.
- Premature optimization is a style smell — clarity wins until a measurement says otherwise.
- Note the hot path with a comment if you intentionally trade clarity for speed.
- Avoid quadratic blowups, N+1 queries, and unbounded buffers in code that handles untrusted volume.

## Risky / irreversible actions

- **Confirm before destructive or shared-state operations.** Examples: `rm -rf`, dropping tables, deleting branches, killing processes, force-push, mass file rewrites, schema migrations, dependency downgrades, modifying CI/CD pipelines, posting to external services (Slack, email, GitHub comments, PRs).
- Authorization is scope-limited. Approval for one destructive action does not extend to similar actions later.
- When stuck, fix the root cause — don't use destructive shortcuts (`--no-verify`, `git reset --hard`, deleting lockfiles) to bypass safety checks.
- Investigate unfamiliar files, branches, or state before deleting or overwriting — it may be in-progress work.

## Testing

- Run the relevant test/lint/typecheck command for every touched file before declaring a change done. If a project skill (e.g. `test-runner`) codifies the matrix, follow it; otherwise infer from the toolchain.
- Prefer adding a failing test first when fixing a bug, then making it pass. Skip only when the bug is config/infra (no meaningful unit to assert on).
- Manual verification beats "looks right" for UI/CLI work — run the thing.
- Test a GitHub Actions `run:` block by extracting it and running it under `bash` with the runner's options (`set -euo pipefail`), not in zsh.

## Git

- Conventional commits (`feat:`, `fix:`, `refactor:`, `docs:`, `chore:`, `test:`, `perf:`, `build:`, `ci:`).
- **Prefer single-line commits:** `<type>(<scope>): <concise description>`. Include the scope and keep the description tight.
- Subject ≤ 50 chars, imperative mood, no trailing period. Add a body **only when critically necessary** — when the "why" can't be inferred from the diff or subject; wrap at ~72.
- One logical change per commit. Squash noise locally before pushing.
- Never force-push to `main`/`master`. Force-push to feature branches only with `--force-with-lease`.
- Branch names: `kebab-case`, prefixed by type (`feat/`, `fix/`, `chore/`).
- PR titles mirror the commit style.
- **Project commit/PR conventions override these defaults.** If a repo's `CLAUDE.md`, `CONTRIBUTING.md`, or commit history shows a different style (gitmoji, ticket prefixes, custom scopes), follow that.

## Working in any repository

- Read the repo's `CLAUDE.md` and any files under `.claude/` before acting. **Project rules override these defaults.**
- Prefer reading existing patterns over generating new abstractions. Consistency with what's already in the repo wins.

## Session learnings (feedback loop)

- At session end (or when the user invokes `/session-learnings`), capture corrections, repeated mistakes, validated successes, and missing context, then propose durable updates (memory / global CLAUDE.md / project CLAUDE.md). Propose only; let the user accept.
- Destinations and full workflow live in `~/.claude/skills/session-learnings/SKILL.md` — that skill is the source of truth.

## Editor / OS

- Neovim is my primary editor (config under `~/.config/nvim`).
- macOS workstation; tools installed via Homebrew where possible.
- `cp`/`mv` are interactive-aliased (`-i`) in my shell — use `/bin/cp -f` (or `command cp`) for scripted, non-interactive overwrites.
- The shell is zsh: write `${var}:path` (zsh reads `$var:c…` as a modifier), never name a variable `status` (read-only), and run multi-line scripts with `bash -c`.
