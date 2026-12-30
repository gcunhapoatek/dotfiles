# Brewfile for the dotfiles in this repo.
# Install everything: brew bundle --file=Brewfile
# Show what's missing:  brew bundle check --file=Brewfile

# ----- Taps -----
tap "nikitabobko/tap", trusted: { cask: "aerospace" }                      # provides the aerospace cask
tap "FelixKratz/formulae", trusted: { formulae: ["sketchybar", "borders"] } # provides sketchybar and borders

# ----- Core dotfile management -----
brew "stow"                         # symlink farm — drives this repo
brew "jq"                           # JSON parsing: Claude Code hooks and statusline, `make check`, sketchybar media_stream.sh

# ----- Shell experience (sourced/init'd by zsh/.zshrc) -----
brew "fzf"                          # fuzzy finder, sourced by .zshrc
brew "fd"                           # gitignore-aware file list for fzf CTRL-T
brew "zoxide"                       # smarter cd, init'd by .zshrc
brew "fastfetch"                    # boot banner in .zshrc
brew "bat"                          # MANPAGER and fzf previews in .zshrc
brew "vivid"                        # Catppuccin Mocha LS_COLORS, exported in .zshrc
brew "zsh-autosuggestions"          # sourced by .zshrc
brew "zsh-syntax-highlighting"      # sourced last by .zshrc

# ----- Terminal tools mapped 1:1 to dotfile packages -----
brew "btop"                         # → btop/ package
brew "eza"                          # → eza/ package
brew "lazygit"                      # → lazygit/ package
brew "neovim"                       # → nvim/ package, also $EDITOR
brew "tree-sitter-cli"              # CLI used by nvim-treesitter main branch to build parsers
brew "ripgrep"                      # required by snacks.picker grep + vim grepprg
brew "yazi"                         # → yazi/ package (ships `ya`, the flavor package manager)

# ----- yazi preview backends (optional; each enables one preview type) -----
brew "ffmpeg"                       # video thumbnails
brew "poppler"                      # PDF previews
brew "sevenzip"                     # archive previews and extraction
brew "resvg"                        # SVG previews
brew "imagemagick-full", link: :overwrite # font, HEIC and JPEG XL previews; keg-only, so linked here

# ----- CLI helpers called by zsh custom functions -----
brew "zstd"                         # .zst/.tar.zst for `extract` (bsdtar shells out to it)

# ----- Lint / validation (local mirror of .github/workflows/lint.yml) -----
brew "shellcheck"                   # shell script linter, per CLAUDE.md validation matrix
brew "stylua"                       # lua formatter for nvim/ — `stylua --check`
brew "lua-language-server"          # on PATH for Claude Code's lua-lsp plugin (nvim uses mason's copy)

# ----- Language toolchains and package managers -----
brew "go"                           # mason builds goimports/gofumpt with it
brew "pnpm"                         # Node package manager; store cache is in the zsh disk cleanup
brew "uv"                           # Python package manager; cache is in the zsh disk cleanup

# ----- Git stack -----
brew "gh"                           # github cli, → gh/ package
brew "git-delta"                    # diff pager (referenced by [core] pager = delta)

# ----- AWS -----
brew "awscli"                       # `aws`, called by awsfed in .zshrc

# ----- Salesforce -----
brew "sf"                           # salesforce cli; SF_* env in .zshenv

# ----- GPG signing (used by ~/.gitconfig.local: commit.gpgSign = true) -----
brew "gnupg"
brew "pinentry-mac"                 # macOS-native passphrase prompt for gpg-agent

# ----- Status bar and window chrome (aerospace/ and sketchybar/ packages) -----
brew "sketchybar"                   # macOS status bar → sketchybar/ package
brew "borders"                      # JankyBorders — focused-window borders, launched by aerospace after-startup-command
brew "media-control"                # now-playing stream for sketchybar media_stream.sh (nowplaying-cli returns null on macOS 26)

# ----- GUI apps -----
cask "aerospace"                    # tiling window manager → aerospace/ package
cask "ghostty"                      # terminal emulator → ghostty/ package
cask "brave-browser"

# ----- Fonts -----
cask "font-fira-code-nerd-font"     # Ghostty font-family → ghostty/ package
cask "font-sketchybar-app-font"     # ligature glyphs for sketchybar front_app icon
