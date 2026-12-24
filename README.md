# dotfiles

Personal dotfiles for macOS, managed with [GNU Stow](https://www.gnu.org/software/stow/).

Each top-level directory is a **stow package** mirroring a path relative to
`$HOME`. Stowing symlinks a package's contents into `$HOME` — e.g.
`make stow PKG=aerospace` links `~/.config/aerospace/aerospace.toml` back into
the repo. `scripts/` holds repo helpers and is not a package; dot-directories
(`.github/`, `.claude/`, …) are never treated as packages either.

## Prerequisites

- macOS with [Homebrew](https://brew.sh) and the Xcode command line tools
  (they provide `make` and `git`).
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
```

Then put personal identity and secrets in the gitignored
[`*.local` overrides](#per-machine-overrides-local) and, once Node is set up,
run `make skills`. `make check` confirms everything is wired.

### Node

Node comes from nvm only; don't add a brew `node`. `zsh/.zshenv` and
`zsh/.zshrc` already wire nvm up, so install it without letting its installer
edit the profile (`~/.zshrc` is a symlink into this repo), then set a default:

```bash
PROFILE=/dev/null bash -c 'curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.42.0/install.sh | bash'
nvm install --lts
nvm alias default --lts node   # .zshenv puts this version on PATH for non-interactive shells
make skills
```

Check the [nvm README](https://github.com/nvm-sh/nvm) for a newer install tag.

## Packages

| Package | Stowed to | Contents |
| --- | --- | --- |
| `aerospace` | `~/.config/aerospace/` | AeroSpace tiling window manager; launches JankyBorders (`borders`) and SketchyBar's event bridge at startup |
| `agents` | `~/.agents/` | Lock file for third-party agent skills (see [`make skills`](#commands)) |
| `bat` | `~/.config/bat/` | `bat` config |
| `btop` | `~/.config/btop/` | `btop` config and themes |
| `claude` | `~/.claude/` | Global Claude Code config: `CLAUDE.md`, `settings.json`, agents, hooks, skills, status line |
| `eza` | `~/.config/eza/` | `eza` theme |
| `fastfetch` | `~/.config/fastfetch/` | `fastfetch` config |
| `gh` | `~/.config/gh/` | GitHub CLI `config.yml` (not `hosts.yml`) |
| `ghostty` | `~/.config/ghostty/` | Ghostty terminal config and themes |
| `git` | `~/.gitconfig` | Git config; identity comes from `~/.gitconfig.local` |
| `lazygit` | `~/.config/lazygit/` | `lazygit` config |
| `nvim` | `~/.config/nvim/` | Neovim config (lazy.nvim, needs nvim 0.13+) |
| `sketchybar` | `~/.config/sketchybar/` | SketchyBar config and plugins |
| `yazi` | `~/.config/yazi/` | `yazi` config and flavor lock (Catppuccin Mocha) |
| `zsh` | `~/` | `.zshrc`, `.zprofile`, `.zshenv`, `~/.config/zsh/` (oh-my-zsh `custom/`, syntax-highlighting theme) |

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

`make check` runs, in order, and reports all failures before exiting. Each step
is also its own target (`make check-stow`, `check-brew`, `check-parity`,
`check-claude`, `check-skills`, `check-syntax`):

1. `stow -n` on every package (conflicts with existing files in `$HOME`)
2. `brew bundle check` (missing Homebrew dependencies)
3. `scripts/check-aerospace-workspaces.sh` (AeroSpace and SketchyBar workspace lists agree)
4. `scripts/check-claude-config.sh` (settings and lock JSON, hook paths and exec bits, `bash -n` + `shellcheck` on scripts, agent and skill frontmatter, hook regression tests)
5. `scripts/agent-skills.sh check` (every locked skill is installed)
6. `bash -n`, `zsh -n`, `stylua --check` and `jq empty` over tracked files, mirroring CI

## Claude Code config

The `claude` package is the global Claude Code setup: sandbox and permission
rules in `settings.json` (which also cover credential edits and Slack writes), a
PreToolUse hook that guards shell commands, a shell-lint PostToolUse hook, and
a status line. Hook behaviour is pinned by
`scripts/test-claude-hooks.sh`.

`settings.json` also registers the plugin marketplaces `caveman` and `chassis`
and enables the `caveman` and `lua-lsp` plugins (`chassis` is registered but no
plugin from it is enabled). On a fresh machine, check `/plugin` that they are
installed.

Edit the files under `claude/.claude/` in this repo, not the live `~/.claude/`
copies: `permissions.deny` blocks Write/Edit on `~/.claude/settings.json`,
`~/.claude/hooks/` and `~/.claude/statusline.sh`. Editing the repo copies of those
files prompts first, and the sandbox blocks shell writes to the hooks (so does any
git command that would change them); these rules assume the repo is cloned at
`~/Developer/dotfiles`. After changing which files `settings.json` references,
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
  `~/.agents/skills/`. Only the lock (`agents/.agents/.skill-lock.json`) is
  tracked. The skills CLI version is pinned in `scripts/agent-skills.sh`, but
  skills themselves install each source's latest.
- `claude/.claude/` is a whitelist in `.gitignore`: only `CLAUDE.md`,
  `settings.json`, `agents/`, `hooks/`, `skills/` and `statusline.sh` are
  tracked; runtime state and secrets are not.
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
