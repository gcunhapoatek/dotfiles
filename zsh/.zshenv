# Sourced for every shell (interactive, non-interactive, scripts).
# Env vars here are visible to `ssh host cmd`, and script subshells.

typeset -U path PATH

# Defense-in-depth: clear nvm lazy-load wrappers leaked from a parent shell
# without their helper. The wrappers and helpers are normally carried together
# via Claude Code's shell snapshot (helpers are hyphen-named so the snapshot
# keeps them). If a wrapper ever arrives without nvm-lazy-load, drop it so the
# real node/npm/npx on PATH (added below) resolve instead of recursing until
# FUNCNEST aborts. .zshrc redefines the wrappers afterward for interactive
# shells. Lives in .zshenv (not .zprofile) so it also covers non-login shells
# such as the Claude Code sandbox, which skip .zprofile.
if ! typeset -f nvm-lazy-load >/dev/null 2>&1; then
  unset -f nvm node npm npx 2>/dev/null
fi

# Expose the nvm "default" node version to subprocesses (the Claude Code
# sandbox, nvim → vtsls, mason-installed prettierd/eslint_d, etc.). The
# lazy-load in .zshrc only wraps `node` as a shell function — that wrapper
# never reaches child processes, and non-login shells never source it. This
# adds the real binary to PATH without sourcing nvm. Must live in .zshenv:
# non-login / non-interactive shells skip .zprofile, so a PATH entry there
# never reaches them. Set the default with `nvm alias default <ver>`.
# .zprofile calls this again: macOS path_helper (/etc/zprofile) and brew
# shellenv push their entries ahead of it in login shells.
export NVM_DIR="$HOME/.nvm"

nvm-prepend-default-bin() {
  # A node already on PATH is the parent's `nvm use`: keep it in front.
  local -a active=(${(M)path:#$NVM_DIR/versions/node/*/bin})
  active=(${^active}(N-/))
  if (( $#active )); then
    path=("$active[1]" $path)
    return 0
  fi
  local version alias_file="$NVM_DIR/alias/default" hops=0
  # Aliases chain (default → lts/* → lts/lithium → v26.13.1): follow alias
  # files until the value is no longer one. Bounded in case of a cycle.
  while [[ -f $alias_file ]] && (( hops++ < 5 )); do
    version="$(<"$alias_file")"
    alias_file="$NVM_DIR/alias/$version"
  done
  [[ -n $version ]] || return 0
  # nvm stores "22.22.2" but directories are "v22.22.2". A partial "22", or
  # "node"/"stable", means the highest installed version that matches.
  local -a found
  case $version in
    node|stable) found=($NVM_DIR/versions/node/v*/bin(Nn/)) ;;
    *) found=($NVM_DIR/versions/node/v${version#v}{,.*}/bin(Nn/)) ;;
  esac
  (( $#found )) && path=("$found[-1]" $path)
  return 0
}
nvm-prepend-default-bin

# Same for SDKMAN: without this, shells that never read .zshrc resolve `java`
# to macOS's /usr/bin/java stub and see no JAVA_HOME. Mirrors what
# sdkman-init.sh does per candidate (current/bin on PATH, <NAME>_HOME) without
# its ~250ms cost; .zshrc lazy-loads the `sdk` command itself. .zprofile calls
# this again for the same path_helper reason as above.
export SDKMAN_DIR="$HOME/.sdkman"

sdkman-prepend-candidates() {
  local candidate_dir name
  local -a active
  for candidate_dir in "$SDKMAN_DIR"/candidates/*/current(N); do
    name=${candidate_dir:h:t}
    # Likewise, a version already on PATH is the parent's `sdk use`.
    active=(${(M)path:#$SDKMAN_DIR/candidates/$name/*/bin})
    active=(${^active}(N-/))
    (( $#active )) && candidate_dir=${active[1]:h}
    path=("$candidate_dir/bin" $path)
    export "${(U)name}_HOME=$candidate_dir"
  done
}
sdkman-prepend-candidates

export EDITOR="nvim"

# Salesforce CLI: no ~/.sf log files, no telemetry, and Homebrew does the updates.
export SF_DISABLE_LOG_FILE=true
export SF_DISABLE_TELEMETRY=true
export SF_AUTOUPDATE_DISABLE=true

export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"

# eza on macOS ignores XDG_CONFIG_HOME, so point it at theme.yml directly.
export EZA_CONFIG_DIR="$XDG_CONFIG_HOME/eza"
