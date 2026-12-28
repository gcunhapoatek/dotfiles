<div align="center">

# dotfiles

Personal dotfiles for macOS, managed with [GNU Stow](https://www.gnu.org/software/stow/).

[![lint](https://github.com/gcunhapoatek/dotfiles/actions/workflows/lint.yml/badge.svg)](https://github.com/gcunhapoatek/dotfiles/actions/workflows/lint.yml)

[Setup](#setup) | [Packages](#packages) | [Commands](#commands) | [Claude Code](#claude-code-config) | [Overrides](#per-machine-overrides-local)

</div>

Each top-level directory is a **stow package** mirroring a path relative to
`$HOME`. Stowing symlinks a package's contents into `$HOME`:

```text
file in this repo                               symlink in $HOME

aerospace/.config/aerospace/aerospace.toml  ◀──  ~/.config/aerospace/aerospace.toml
git/.gitconfig                              ◀──  ~/.gitconfig
nvim/.config/nvim/init.lua                  ◀──  ~/.config/nvim/init.lua
zsh/.zshrc                                  ◀──  ~/.zshrc
```

`scripts/` holds repo helpers and is not a package; dot-directories
(`.github/`, `.claude/`, …) are never treated as packages either.

## Prerequisites

- macOS with [Homebrew](https://brew.sh) and the Xcode command line tools
  (they provide `make` and `git`). If the installer's "Next steps" created
  `~/.zprofile`, run `mv ~/.zprofile ~/.zprofile.bak` before `make install`;
  stow won't overwrite a regular file. The tracked `zsh/.zprofile` already runs
  `brew shellenv`, so move anything else worth keeping to `~/.zprofile.local`.
  Skip this if `~/.zprofile` is already a symlink into the repo.
- **oh-my-zsh**, in any order relative to `make install`: the `zsh` package keeps
  its `custom/` under `~/.config/zsh/custom` (`ZSH_CUSTOM`), so stowing never
  creates `~/.oh-my-zsh`. Keep the installer away from the stowed `~/.zshrc`:

  ```bash
  KEEP_ZSHRC=yes RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
  rm -f ~/.zshrc   # if the installer wrote its template; stow won't overwrite a regular file
  ```

  Without oh-my-zsh, `.zshrc` prints a warning and falls back to a bare `compinit`.
- **Node via nvm**, only needed for `make skills` and the playwright-cli skill —
  see [Node](#node). Everything else (`stow`, `jq`, `shellcheck`, …) comes from
  the `Brewfile`.

## Setup

```bash
git clone <this-repo> ~/Developer/dotfiles
cd ~/Developer/dotfiles
make install   # brew bundle + symlink every package into $HOME
ya pkg install # fetch the yazi flavor locked in package.toml
brew services start sketchybar   # status bar, starts at login
open -a AeroSpace                # first launch; it starts at login afterwards
```

Then put personal identity and secrets in the gitignored
[`*.local` overrides](#per-machine-overrides-local) and, once Node is set up,
run `make skills`. `make check` confirms everything is wired.

### Node

Use Node from nvm. Homebrew's `node` is also installed, as a dependency of `sf`,
but the nvm default comes first on `PATH`; don't add `node` to the `Brewfile`.

> [!WARNING]
> `zsh/.zshenv` and `zsh/.zshrc` already wire nvm up. Install it without letting
> its installer edit the profile: `~/.zshrc` is a symlink into this repo.

```bash
PROFILE=/dev/null bash -c 'curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.42.0/install.sh | bash'
nvm install --lts
nvm alias default "$(nvm current)"   # .zshenv puts this version on PATH for non-interactive shells
make skills
```

Check the [nvm README](https://github.com/nvm-sh/nvm) for a newer install tag.

## Packages

### Desktop

| Package | Stowed to | Contents |
| --- | --- | --- |
| `aerospace` | `~/.config/aerospace/` | AeroSpace tiling window manager; launches JankyBorders (`borders`) and SketchyBar's event bridge at startup |
| `sketchybar` | `~/.config/sketchybar/` | SketchyBar config and plugins |
| `ghostty` | `~/.config/ghostty/` | Ghostty terminal config and themes |

### Shell and terminal tools

| Package | Stowed to | Contents |
| --- | --- | --- |
| `zsh` | `~/` | `.zshrc`, `.zprofile`, `.zshenv`, `~/.config/zsh/` (oh-my-zsh `custom/`, syntax-highlighting theme) |
| `bat` | `~/.config/bat/` | `bat` config |
| `eza` | `~/.config/eza/` | `eza` theme |
| `yazi` | `~/.config/yazi/` | `yazi` config and flavor lock (Catppuccin Mocha) |
| `btop` | `~/.config/btop/` | `btop` config and themes |
| `fastfetch` | `~/.config/fastfetch/` | `fastfetch` config |

### Editor and Git

| Package | Stowed to | Contents |
| --- | --- | --- |
| `nvim` | `~/.config/nvim/` | Neovim config (lazy.nvim, needs nvim 0.13+) |
| `git` | `~/.gitconfig` | Git config; identity comes from `~/.gitconfig.local` |
| `lazygit` | `~/.config/lazygit/` | `lazygit` config |
| `gh` | `~/.config/gh/` | GitHub CLI `config.yml` (not `hosts.yml`) |

### AI agents

| Package | Stowed to | Contents |
| --- | --- | --- |
| `claude` | `~/.claude/` | Global Claude Code config: `CLAUDE.md`, `settings.json`, agents, hooks, skills, status line, keybindings |
| `agents` | `~/.agents/` | Lock file for third-party agent skills (see [`make skills`](#commands)) |

`.stowrc` sets `--no-folding`, so every file gets its own symlink; this is safe
for tools that write runtime files into `~/.config/<tool>/`. It also ignores
nested `.claude` directories.

## Commands

`make help` lists everything.

| Target | What it does |
| --- | --- |
| `make install` | Bootstrap: `brew bundle` + restow everything |
| `make brew` | Install or update Homebrew dependencies from the `Brewfile` |
| `make restow` | Re-symlink every package (idempotent) |
| `make stow PKG=nvim` / `make unstow PKG=nvim` | One package |
| `make status` | Per-package stow state (linked, drift, conflict) and per-machine override files |
| `make check` | Run every check below; exits non-zero if any fails |
| `make skills` | Install the third-party agent skills recorded in the lock (needs Node) |
| `make skills-update` | Update those skills and the lock (needs Node); commit the lock diff |
| `make sketchybar-icon-map` | Refresh SketchyBar's app-font icon map from the latest upstream release |
| `make clean` | Unstow every package |

<details>
<summary><b>What <code>make check</code> runs</b></summary>

<br>

It runs these in order and reports all failures before exiting. Each step is
also its own target (`make check-stow`, `check-brew`, `check-parity`,
`check-claude`, `check-skills`, `check-syntax`, `check-ghostty`):

1. `stow -n` on every package (conflicts with existing files in `$HOME`)
2. `brew bundle check` (missing Homebrew dependencies)
3. `scripts/check-aerospace-workspaces.sh` (AeroSpace and SketchyBar workspace lists agree)
4. `scripts/check-claude-config.sh` (settings and lock JSON, hook paths and exec bits, `bash -n` + `shellcheck` on scripts, agent and skill frontmatter, hook regression tests)
5. `scripts/agent-skills.sh check` (every locked skill is installed)
6. `shellcheck` (errors only), `bash -n`, `zsh -n`, `stylua --check` and `jq empty` over tracked files, mirroring CI
7. `ghostty +validate-config` on the tracked Ghostty config (local only; CI runs on Linux)

</details>

## Claude Code config

The `claude` package is the global Claude Code setup:

- **Sandbox and permission rules** in `settings.json`, which also cover
  credential reads and edits, and Slack writes.
- **PreToolUse hook** that blocks force-pushes to, and deletion of, protected
  branches.
- **PostToolUse hook** that lints shell scripts.
- **Status line.**

Hook behaviour is pinned by `scripts/test-claude-hooks.sh`.

`settings.json` also enables the `lua-lsp` plugin. On a fresh machine, check
`/plugin` that it is installed.

> [!IMPORTANT]
> Edit the files under `claude/.claude/` in this repo, not the live `~/.claude/`
> copies.

Editing `~/.claude/settings.json` prompts first, while `permissions.deny` blocks
Write/Edit on `~/.claude/hooks/` and `~/.claude/statusline.sh`. Editing the repo
copies of all three prompts first, and the sandbox blocks shell writes to the
hooks and `statusline.sh` (so does any git command that would change them); these
rules assume the repo is cloned at `~/Developer/dotfiles`. After changing which files `settings.json` references,
re-run `make stow PKG=claude` so the symlinks match.

## Per-machine overrides (`*.local`)

Identity and secrets stay out of the repo. `*.local` is gitignored, and the
tracked configs source these files when present:

| Override | Used by | For |
| --- | --- | --- |
| `~/.gitconfig.local` | `git/.gitconfig` | `[user]`, `commit.gpgSign`, work `includeIf` and per-client `repo` entries; included last, so it overrides tracked values |
| `~/.zshrc.local` | `zsh/.zshrc` | private aliases, API keys, per-machine PATH |
| `~/.zprofile.local` | `zsh/.zprofile` | login-shell secrets |

## Not tracked (intentional)

- `gh/hosts.yml` — auth tokens; only `config.yml` is stowed.
- `~/.gnupg/` — including `gpg-agent.conf` and its `pinentry-program` line.
  The Brewfile installs `gnupg` and `pinentry-mac`; point gpg-agent at
  `pinentry-mac` by hand.
- `~/.config/yazi/flavors/` — installed by `ya pkg install` from the tracked
  `yazi/.config/yazi/package.toml`, not vendored.
- oh-my-zsh itself, nvm and sdkman — installed separately. Only
  `zsh/.config/zsh/custom/` (its `ZSH_CUSTOM`) is tracked.
- Third-party agent skills — `make skills` installs them into
  `~/.claude/skills/`. Only the lock (`agents/.agents/.skill-lock.json`) is
  tracked. The skills CLI version is pinned in `scripts/agent-skills.sh`, but
  skills themselves install each source's latest.
- `claude/.claude/` is a whitelist in `.gitignore`: only `CLAUDE.md`,
  `settings.json`, `agents/`, `hooks/`, `rules/`, `skills/` and `statusline.sh`
  are tracked; runtime state and secrets are not.
- Exception: `.claude/skills/playwright-cli/` at the repo root is vendored on
  purpose. The playwright-cli tool generates it; regenerating overwrites edits.

## Scripts

| Script | Purpose |
| --- | --- |
| `scripts/agent-skills.sh` | `install`, `update` or `check` the locked agent skills |
| `scripts/check-aerospace-workspaces.sh` | Fail if AeroSpace and SketchyBar workspace lists differ |
| `scripts/check-claude-config.sh` | Validate the Claude config and run the hook tests |
| `scripts/test-claude-hooks.sh` | Regression tests for the Claude hooks |
| `scripts/refresh-sketchybar-icon-map.sh` | Download the latest SketchyBar app-font icon map |

## CI

`.github/workflows/lint.yml` runs on pull requests and pushes to `main`, on
Linux: `shellcheck` (errors only, `zsh/` excluded), `bash -n` on tracked `*.sh`,
`zsh -n` on the `zsh` package, `stylua --check` on the Neovim config, a stow
dry-run plus `jq empty` on tracked JSON, workspace parity, and the Claude config
check. The Homebrew and agent-skills checks only run locally.
