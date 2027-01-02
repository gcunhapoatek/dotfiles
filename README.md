<div align="center">

# dotfiles

Personal dotfiles for macOS, managed with [GNU Stow](https://www.gnu.org/software/stow/).

[![lint](https://github.com/gcunhapoatek/dotfiles/actions/workflows/lint.yml/badge.svg)](https://github.com/gcunhapoatek/dotfiles/actions/workflows/lint.yml)

</div>

Each top-level directory except `scripts/` is a **stow package** that mirrors
`$HOME`. Stowing it symlinks each file into place:

```text
git/.gitconfig              ◀──  ~/.gitconfig
nvim/.config/nvim/init.lua  ◀──  ~/.config/nvim/init.lua
```

## Prerequisites

1. **[Homebrew](https://brew.sh)** and the Xcode command line tools. Stow won't
   overwrite a regular file, so if the installer created `~/.zprofile`, move it
   away. The tracked one already runs `brew shellenv`; until `make install`
   links it, run that yourself so this terminal finds `brew`.

   ```bash
   mv ~/.zprofile ~/.zprofile.bak   # skip if it is already a symlink into this repo
   eval "$(/opt/homebrew/bin/brew shellenv)"
   ```

2. **oh-my-zsh**, before or after `make install`. Keep its installer away from
   `~/.zshrc`:

   ```bash
   KEEP_ZSHRC=yes RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
   rm -f ~/.zshrc   # only before `make install`, if the installer wrote its template
   ```

## Setup

Stow won't overwrite a regular file. Before `make install`, move aside any of
these that other tools have already created:

- `~/.gitconfig` (keep identity in `~/.gitconfig.local`)
- `~/.claude/settings.json`
- `~/.config/gh/config.yml`

```bash
git clone <this-repo> ~/Developer/dotfiles   # the Claude permission rules assume this path
cd ~/Developer/dotfiles
make install                     # brew bundle + symlink every package
ya pkg install                   # yazi flavor
brew services start sketchybar   # starts at login from now on
open -a AeroSpace                # starts at login from now on
```

Two macOS settings, both under System Settings:

- **Menu Bar:** set "Automatically hide and show the menu bar" to **Always**, so
  SketchyBar can take its place.
- **Privacy & Security → Accessibility:** allow AeroSpace, which needs it to
  manage windows.

Then add identity and secrets to the [`*.local` files](#per-machine-overrides-local)
and run `make check`. It reports missing agent skills until you finish the Node
step.

### Node

Needed for `make skills`, the playwright-cli skill, and Neovim's `prettierd` and
most language servers. Use nvm; don't add `node` to the `Brewfile`.
`PROFILE=/dev/null` stops the installer from editing `~/.zshrc`, which is a
symlink into this repo and already loads nvm.

```bash
PROFILE=/dev/null bash -c 'curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.42.0/install.sh | bash'
nvm install --lts
nvm alias default "$(nvm current)"   # .zshenv puts this version on PATH
make skills
npm install -g @playwright/cli@latest   # the `playwright-cli` command
```

## Packages

Stowed to `~/.config/<package>/` unless noted.

| Package | Contents |
| --- | --- |
| `aerospace` | Tiling window manager; also starts JankyBorders and SketchyBar's event bridge |
| `agents` | Lock file for third-party agent skills (`~/.agents/`) |
| `bat` | Config |
| `btop` | Config and themes |
| `claude` | Global Claude Code config (`~/.claude/`) |
| `eza` | Theme |
| `fastfetch` | Config |
| `gh` | GitHub CLI `config.yml` |
| `ghostty` | Terminal config and themes |
| `git` | `~/.gitconfig` |
| `lazygit` | Config |
| `nvim` | Neovim config (lazy.nvim, needs nvim 0.13+) |
| `sketchybar` | Status bar config and plugins |
| `yazi` | Config and flavor lock |
| `zsh` | `~/.zshrc`, `~/.zprofile`, `~/.zshenv`, and oh-my-zsh `custom/` in `~/.config/zsh/` |

## Commands

`make help` lists every target. The everyday ones:

```bash
make restow          # re-symlink every package
make stow PKG=nvim   # one package; `make unstow PKG=nvim` removes it
make status          # stow drift, conflicts and override files
make check           # run every check; CI runs the ones that work on Linux
```

## Claude Code config

Edit the files under `claude/.claude/` in this repo, not the live `~/.claude/`
copies. Run `make stow PKG=claude` after adding a file. On a fresh machine,
check in `/plugin` that `lua-lsp` is installed.

## Per-machine overrides (`*.local`)

Gitignored, and loaded by the tracked configs when present:

| File | For |
| --- | --- |
| `~/.gitconfig.local` | `[user]`, commit signing, work `includeIf`; included last, so it wins |
| `~/.zshrc.local` | Private aliases, API keys, per-machine PATH |
| `~/.zprofile.local` | Login-shell secrets |
| `~/.config/sketchybar/weather.local` | City for the weather item, on one line; without it wttr.in guesses from your IP |

## Client accounts

Put client repos in `~/Developer/clients/<client>/` and their `[user]` settings
in `~/.config/git/clients/<client>.inc`, then add to `~/.gitconfig.local`:

```ini
[includeIf "gitdir:~/Developer/clients/<client>/"]
    path = ~/.config/git/clients/<client>.inc
[includeIf "hasconfig:remote.*.url:git@<host>:*/**"]   # clones elsewhere
    path = ~/.config/git/clients/<client>.inc
```

Log in with `gh auth login -h <host>`. For a second github.com account, match
`https://github.com/<org>/**` instead, set
`GH_CONFIG_DIR="$HOME/.config/gh/accounts/<client>"` (for example with
`direnv`) before logging in, and clone over HTTPS.

## Not tracked (intentional)

- `~/.config/gh/hosts.yml`: auth tokens.
- `~/.gnupg/`: point `gpg-agent` at `pinentry-mac` by hand.
- yazi flavors: installed by `ya pkg install`.
- oh-my-zsh, nvm and sdkman: installed separately.
- Third-party agent skills: `make skills` installs each source's latest; only
  the lock is tracked.

`.claude/skills/playwright-cli/` is vendored on purpose. The tool regenerates
it, so don't edit it by hand.
