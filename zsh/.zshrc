# Interactive shells only. Env that scripts and subprocesses need lives in
# .zshenv; login-time PATH (Homebrew, ~/.local/bin) lives in .zprofile.
#
# Order matters:
#   1. oh-my-zsh (runs compinit; later sections rely on compdef)
#   2. tool config: fzf, completions, nvm, SDKMAN, oktoast
#   3. ~/.zshrc.local, so per-machine values override everything above
#   4. banner, zoxide, then the zle plugins (syntax-highlighting last)
#
# Tools from the Brewfile are used unguarded, so a missing one fails loudly
# (run `make install`). Only tools installed some other way get a
# `(( $+commands[...] ))` check.

# --- oh-my-zsh ---------------------------------------------------------------

export ZSH="$HOME/.oh-my-zsh"
# Outside $ZSH, so stowing never pre-creates ~/.oh-my-zsh (its installer aborts
# when that exists).
export ZSH_CUSTOM="$XDG_CONFIG_HOME/zsh/custom"
ZSH_THEME="fox-mini"
plugins=(git)

# Single-user machine: skip oh-my-zsh's insecure-completion handling (~30ms per shell).
ZSH_DISABLE_COMPFIX=true

zstyle ':omz:update' mode reminder

# oh-my-zsh only raises these. hist_expire_dups_first needs HISTSIZE > SAVEHIST.
HISTSIZE=120000
SAVEHIST=100000

# zsh-cache <name> <command...> — cache a command's output under
# $XDG_CACHE_HOME/zsh/<name>.zsh and leave its path in $REPLY. Tool init output
# only changes when the tool does, and each fork costs ~10ms per shell. The cache
# is rebuilt when missing, when the (symlink-resolved) binary was installed after
# it, or when this file is newer (the arguments may have changed). Install time
# is the binary's ctime: brew keeps the bottle's build date as the mtime.
# Hyphenated, not underscored: Claude Code's shell snapshot drops `_` functions.
zmodload -F zsh/stat b:zstat
zsh-cache() {
  local file="$XDG_CACHE_HOME/zsh/$1.zsh" bin="${commands[$2]:A}"
  local -a installed cached
  zstat -A installed +ctime "$bin" 2>/dev/null
  zstat -A cached +mtime "$file" 2>/dev/null
  if [[ ! -s $file || ~/.zshrc -nt $file ]] || (( installed[1] > cached[1] )); then
    mkdir -p "${file:h}"
    # Renamed into place: other shells must never source a half-written file.
    local tmp="$file.$$"
    if ! { "${@:2}" >| "$tmp" && mv -f "$tmp" "$file" }; then
      rm -f "$tmp"
      print -u2 "zsh-cache: '${*:2}' failed"
      return 1
    fi
  fi
  REPLY=$file
}

# Before oh-my-zsh: it only sets its plain LS_COLORS default when this is empty.
zsh-cache ls-colors vivid generate catppuccin-mocha && export LS_COLORS="$(<$REPLY)"

# Not in the Brewfile (its installer needs a clean $ZSH), so check it: a missing
# install must degrade to a warning, not a shell that errors on every prompt.
# Later sections call compdef, which oh-my-zsh's compinit normally provides.
if [[ -r "$ZSH/oh-my-zsh.sh" ]]; then
  source "$ZSH/oh-my-zsh.sh"
else
  print -u2 "oh-my-zsh not found at $ZSH: install it as described in the README prerequisites"
  autoload -Uz compinit && compinit
  autoload -Uz add-zsh-hook
fi

# AeroSpace takes Alt-d: Option+forward Delete kills the next word instead.
# Other Alt keys need no binding: Esc then the key sends the same sequence.
bindkey '^[[3;3~' kill-word

# Ghostty injects this only into the shell it spawns, so `reload` (exec zsh)
# would lose it. The script returns early when already loaded.
if [[ -n $GHOSTTY_RESOURCES_DIR ]]; then
  source "$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration"
fi

# oh-my-zsh sets list-colors to '' (zsh defaults); use LS_COLORS in completion.
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"

# --- Environment -------------------------------------------------------------

export MANPAGER="bat -plman"
export GPG_TTY=$TTY
# Start gpg-agent outside any sandbox: Claude Code's sandboxed `git commit`
# can reach the agent socket but can't spawn the agent itself. Backgrounded and
# disowned: it can take hundreds of ms and nothing in startup needs the agent.
gpgconf --launch gpg-agent &!
# Salesforce CLI: no ~/.sf log files, no telemetry, and Homebrew does the updates.
export SF_DISABLE_LOG_FILE=true
export SF_DISABLE_TELEMETRY=true
export SF_AUTOUPDATE_DISABLE=true

# --- fzf ---------------------------------------------------------------------

export FZF_DEFAULT_OPTS=" \
--color=bg+:-1,bg:-1,spinner:#F5E0DC,hl:#F38BA8 \
--color=fg:#CDD6F4,header:#F38BA8,info:#CBA6F7,pointer:#F5E0DC \
--color=marker:#B4BEFE,fg+:#CDD6F4,prompt:#CBA6F7,hl+:#F38BA8 \
--color=selected-bg:#45475A \
--color=border:#6C7086,label:#CDD6F4"

# fd instead of fzf's built-in walker, which ignores .gitignore. DEFAULT
# covers plain `fzf` (fe, fzfprev); shell integration reads its own vars.
export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git --strip-cwd-prefix'
export FZF_CTRL_T_COMMAND='fd --hidden --follow --exclude .git --strip-cwd-prefix'
export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git --strip-cwd-prefix'

# `**<Tab>` completion unsets FZF_DEFAULT_COMMAND and calls these instead.
_fzf_compgen_path() {
  fd --hidden --follow --exclude .git . "$1"
}
_fzf_compgen_dir() {
  fd --type d --hidden --follow --exclude .git . "$1"
}

fzf_tree_preview='eza --tree --level=2 --color=always --icons=always --all --git-ignore --ignore-glob=.git {}'

# Preview: CTRL-T lists directories too, which bat refuses — tree them with eza.
# fzf's preview is a pipe, not a TTY, so bat needs --decorations=always to keep
# its line numbers.
export FZF_CTRL_T_OPTS="
  --style=full
  --preview '[[ -d {} ]] && $fzf_tree_preview || bat --style=numbers --decorations=always --color=always --line-range=:500 {}'
  --bind 'ctrl-/:change-preview-window(down|hidden|)'"

export FZF_ALT_C_OPTS="--preview '$fzf_tree_preview'"
unset fzf_tree_preview

# History lines are "<n>\t<command>"; {2..} drops the history number. printf,
# not echo: fzf runs binds with $SHELL, and zsh's echo expands \n, \t, ... so
# commands containing backslashes would be copied mangled. The history widget
# indents continuation lines with a tab; perl strips it again.
export FZF_CTRL_R_OPTS="
  --bind 'ctrl-y:execute-silent(printf %s {2..} | perl -0pe \"s/\\n\\t/\\n/g\" | pbcopy)+abort'
  --color header:italic
  --header 'Press CTRL-Y to copy command into clipboard'"

zsh-cache fzf fzf --zsh && source "$REPLY"

# --- Completions -------------------------------------------------------------

# Angular CLI completion, cached: `ng completion script` boots node (~300ms).
# Guarded: ng comes from npm, not the Brewfile.
if (( $+commands[ng] )); then
  zsh-cache ng-completion ng completion script && source "$REPLY"
fi

# claude ships no completion: offer the long flags from its --help option lines.
# Not _gnu_generic: it also parses the descriptions, which makes it error out.
claude-complete() {
  if [[ $PREFIX != -* ]]; then
    _default
    return
  fi
  # One "--flag:description" per line. Option lines are indented two spaces;
  # deeper lines continue the description.
  local -a flags
  flags=(${(f)"$(claude --help | awk '
    function emit(   i, n, word) {
      n = split(spec, word, /[ ,]+/)
      for (i = 1; i <= n; i++)
        if (word[i] ~ /^--[a-zA-Z0-9-]+$/) print word[i] ":" text
      spec = text = ""
    }
    /^  -/ {
      emit()
      sub(/^  /, "")
      if (match($0, /  +/)) {
        spec = substr($0, 1, RSTART - 1)
        text = substr($0, RSTART + RLENGTH)
      } else spec = $0
      next
    }
    /^   / && spec != "" { sub(/^ +/, ""); text = text (text == "" ? "" : " ") $0; next }
    { emit() }
    END { emit() }
  ')"})
  _describe -t options 'claude option' flags
}
compdef claude-complete claude

# --- Node: nvm lazy-load -----------------------------------------------------
# Defer sourcing nvm.sh (~200-500ms) until first use of nvm/node/npm/npx, or
# until entering a directory tree containing .nvmrc. NVM_DIR and the default
# node's PATH entry come from .zshenv.
#
# Helper names use hyphens, not a leading underscore: Claude Code's shell
# snapshot (~/.claude/shell-snapshots/) strips every function whose name starts
# with `_`. The node/npm/npx/nvm wrappers below ARE captured; an underscored
# helper would not be, leaving the wrappers calling a missing function and
# recursing until FUNCNEST aborts. Hyphenated names survive the snapshot.

# Node logo, nf-dev-nodejs (needs a Nerd Font, which every terminal here uses).
NVMRC_NODE_ICON=$''

# nvmrc-msg <color> <message> — print an icon-prefixed, colored status line.
# Colors are zsh %F codes: green (use/install ok), yellow (revert), red (miss).
nvmrc-msg() {
  print -u2 -P "%F{$1}${NVMRC_NODE_ICON}%f  $2"
}

load-nvmrc() {
  local nvmrc_path
  nvmrc_path="$(nvm_find_nvmrc)"

  if [[ -n $nvmrc_path ]]; then
    # nvm_process_nvmrc strips comments and whitespace (.nvmrc allows both).
    local requested
    requested="$(nvm_process_nvmrc "$nvmrc_path")" || return
    local nvmrc_node_version
    nvmrc_node_version=$(nvm version "$requested")

    if [[ $nvmrc_node_version == "N/A" ]]; then
      nvmrc-msg yellow "node %F{cyan}${requested}%f not installed — running %Bnvm install%b"
      nvm install >&2
    elif [[ $nvmrc_node_version != "$(nvm version)" ]]; then
      nvmrc-msg green "switching to node %F{cyan}${nvmrc_node_version}%f %F{8}(.nvmrc)%f"
      nvm use --silent
    fi
  elif [[ -n "$(PWD=$OLDPWD nvm_find_nvmrc)" && "$(nvm version)" != "$(nvm version default)" ]]; then
    nvmrc-msg yellow "left .nvmrc tree — reverting to node %F{cyan}$(nvm version default)%f %F{8}(default)%f"
    nvm use default --silent
  fi
}

nvm-has-nvmrc-in-tree() {
  local dir=$PWD
  while [[ -n $dir ]]; do
    [[ -f $dir/.nvmrc ]] && return 0
    dir=${dir%/*}
  done
  return 1
}

nvm-lazy-load() {
  unset -f nvm node npm npx nvm-lazy-load nvm-chpwd-check nvm-has-nvmrc-in-tree
  add-zsh-hook -d chpwd nvm-chpwd-check
  # Without nvm.sh the load-nvmrc hook would fail on every cd: say so once.
  if [[ ! -s $NVM_DIR/nvm.sh ]]; then
    nvmrc-msg red "nvm not found at %F{cyan}${NVM_DIR}%f — lazy-load skipped"
    return 1
  fi
  source "$NVM_DIR/nvm.sh"
  [[ -s $NVM_DIR/bash_completion ]] && source "$NVM_DIR/bash_completion"
  add-zsh-hook chpwd load-nvmrc
  load-nvmrc
}

nvm-chpwd-check() {
  nvm-has-nvmrc-in-tree && nvm-lazy-load
}

# Interactive shells lazy-load nvm on first use. Non-interactive shells (Claude
# Code's Bash tool, scripts) skip the wrapper and exec the real node/npm/npx
# that .zshenv put on PATH — sourcing nvm.sh costs ~300ms and would be re-paid
# on every command since each runs in a fresh shell. nvm itself isn't a PATH
# binary, so its wrapper always loads.
nvm()  { nvm-lazy-load; nvm  "$@"; }
node() { if [[ -o interactive ]]; then nvm-lazy-load; node "$@"; else command node "$@"; fi; }
npm()  { if [[ -o interactive ]]; then nvm-lazy-load; npm  "$@"; else command npm  "$@"; fi; }
npx()  { if [[ -o interactive ]]; then nvm-lazy-load; npx  "$@"; else command npx  "$@"; fi; }

add-zsh-hook chpwd nvm-chpwd-check
nvm-chpwd-check

# --- Java: SDKMAN lazy-load --------------------------------------------------
# sdkman-init.sh costs ~250ms per shell. Installed candidates are already on
# PATH with their <NAME>_HOME (sdkman-prepend-candidates in .zshenv); defer
# the rest until the first `sdk` call. Safe while sdkman_auto_env=false in
# $SDKMAN_DIR/etc/config — init's chpwd hook is the only thing deferred away.

sdk() {
  unset -f sdk
  source "$SDKMAN_DIR/bin/sdkman-init.sh"
  sdk "$@"
}

# --- oktoast / AWS -----------------------------------------------------------
# Written by the oktoast installer, which looks for these markers: edit in
# place, don't move to ~/.zshrc.local. Its AWS_* exports live in .zprofile.

# oktoast shell function wrapper (auto-sources profile after oktoast commands)
oktoast() {
  local exit_code=0
  command oktoast "$@" || exit_code=$?
  source ~/.zprofile 2>/dev/null
  return $exit_code
}

# oktoast: default SAML auth via Chrome (Okta). Remove or set OKTOAST_PROVIDER=Okta for the API-based provider.
export OKTOAST_PROVIDER=Browser

# awsfed: SSO login. Drop any alias first — it would break the definition.
unalias awsfed 2>/dev/null
awsfed() {
  aws sso login --sso-session default
}

# --- zle plugin settings -----------------------------------------------------
# Read when the plugins are sourced at the bottom; set here so ~/.zshrc.local
# can override them.

ZSH_AUTOSUGGEST_STRATEGY=(history completion)
# Max length of the whole buffer (typed or pasted) that still gets suggestions.
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=100

# --- Per-machine overrides ---------------------------------------------------
# Secrets, work-specific paths, host quirks. Not tracked in the dotfiles repo.
# Sourced after everything it might override, like ~/.zprofile.local.

if [[ -f ~/.zshrc.local ]]; then
  source ~/.zshrc.local
fi

# --- Banner ------------------------------------------------------------------

# Top-level shells only (skip nested tmux/zellij panes and subshells).
if [[ -z $TMUX && -z $ZELLIJ && $SHLVL -eq 1 ]]; then
  fastfetch
fi

# --- Must come last ----------------------------------------------------------

# zoxide asks to be initialised last; only the plugins below must follow it.
zsh-cache zoxide zoxide init zsh && source "$REPLY"

# Brew-installed zle plugins. zsh-syntax-highlighting must be sourced last.
source "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
# Vendored from catppuccin/zsh-syntax-highlighting (ad3dcb5); must precede the plugin.
source "$XDG_CONFIG_HOME/zsh/catppuccin_mocha-zsh-syntax-highlighting.zsh"
source "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
