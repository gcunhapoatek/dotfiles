#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Bash|Monitor). Blocks:
#   - rm with recursive + force flags whose target IS root or home
#     (/, /*, /., ~, ~/*, $HOME, ${HOME:?}, the literal home path) — not paths
#     under them; `\rm` and `/bin/rm` count as rm
#   - classic fork bomb
#   - disk formatting/wiping: mkfs*, newfs_*, diskutil erase*/zeroDisk/
#     secureErase/partitionDisk, dd writing to a device node other than
#     /dev/null, /dev/zero, /dev/std* or /dev/fd/*
#   - force-push to protected branches (main/master/release/prod[uction]),
#     including a bare `git push -f` while one of them is checked out
#   - deleting a protected branch via push (`--delete`/`-d`, `:branch`)
#   - curl/wget piped (directly or through other pipe stages, via sudo/env or
#     an absolute path), process-substituted, or `$(…)`-substituted into a
#     shell interpreter (`bash -c "$(curl …)"`)
#   - `gh` in a call that sandbox.excludedCommands won't match: chained with
#     other commands, or with a file redirect or heredoc (the exclusion only
#     applies when the whole call matches `gh *`; sandboxed gh fails TLS
#     verification and can't read its config)
# Exits 2 (blocks tool call) and prints reason on stderr.
#
# Backslash-newline continuations are joined first. Checks then run against a
# copy of the command with heredoc bodies stripped, so dangerous tokens inside
# commit messages or other `<<EOF` data don't false-positive — unless the
# heredoc feeds a shell interpreter, in which case the body is the script and
# is scanned. Quotes are removed but quoted strings are kept, so
# `bash -c "rm -rf /"` is still caught. The rm, dd, disk and git push checks
# run per simple command (split on ; && || | & newlines and subshell
# delimiters) so flags from one command don't leak into another.
#
# Must stay bash 3.2 compatible: macOS /bin/bash is what `env bash` resolves to.

set -euo pipefail

payload="$(cat)"
cmd="$(printf '%s' "$payload" | jq -r '.tool_input.command // empty')"
[[ -z "$cmd" ]] && exit 0

shells='(sh|bash|zsh|ksh|fish|dash)'

# matches TEXT ERE — true when any line of TEXT matches (grep -E semantics).
# perl slurps all input before deciding, so `printf | …` can't SIGPIPE under
# pipefail, and there's no here-string temp file to fail on an unwritable
# TMPDIR; either would turn a match into a silent pass.
matches() {
  printf '%s' "$1" | perl -e 'my $re = shift; local $/; my $in = <STDIN> // "";
    for (split /\n/, $in) { exit 0 if /$re/ } exit 1' "$2"
}

# Join backslash-newline continuations so `rm -rf \⏎ ~` reads as one command.
joined="$(printf '%s' "$cmd" | perl -0777 -pe 's/\\\n//g')"

# A heredoc fed to a shell (`bash <<EOF`, `<<EOF … | sh`) carries the script
# itself, so keep its body. Otherwise strip heredoc bodies (<<DELIM … DELIM,
# including <<'DELIM', <<"DELIM", and <<-DELIM with tab-indented terminators).
heredoc_to_shell_re="(^|[[:space:];&|(/])${shells}([[:space:]][^|;&]*)?<<|<<-?[[:space:]]*[\"']?[[:alnum:]_]+[\"']?[^|]*\|[[:space:]]*([^|[:space:]]*/)?${shells}([[:space:]]|$)"
if matches "$joined" "$heredoc_to_shell_re"; then
  scan="$joined"
else
  scan="$(printf '%s' "$joined" | perl -0777 -pe '
    s/<<-?\s*([\x27"]?)(\w+)\1[^\n]*\n.*?\n\s*\2\s*(\n|\z)//smg;
  ' 2>/dev/null)" || scan="$joined"
fi

block() {
  printf 'Blocked by ~/.claude/hooks/pre-tool-use.sh: %s\n' "$1" >&2
  printf 'Command: %s\n' "$cmd" >&2
  exit 2
}

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

home_lc="$(lower "${HOME%/}")"

# --- Whole-command checks ---------------------------------------------------

if matches "$scan" ':[[:space:]]*\(\)[[:space:]]*\{[[:space:]]*:[[:space:]]*\|[[:space:]]*:[[:space:]]*&[[:space:]]*\}[[:space:]]*;[[:space:]]*:'; then
  block "fork bomb pattern detected"
fi

# curl/wget, then any pipe stages, then a shell — optionally behind sudo/env
# (with their flags) or an absolute path.
fetch='(curl|wget)[[:space:]][^|;&]*(\|[^|;&]+)*'
shell_cmd="((sudo|env)([[:space:]]+-[^[:space:]|]*)*[[:space:]]+)?([^|[:space:]]*/)?${shells}"
if matches "$scan" "${fetch}\|[[:space:]]*${shell_cmd}([[:space:]]|\$|-)"; then
  block "curl/wget piped into a shell interpreter"
fi
if matches "$scan" "(^|[[:space:]])(${shells}|source|\.)[[:space:]]+<\([[:space:]]*(curl|wget)[[:space:]]"; then
  block "curl/wget process-substituted into a shell interpreter"
fi
# shellcheck disable=SC2016 # matching a literal $( or backtick
subst_re='(\$\(|`)[[:space:]]*(curl|wget)[[:space:]]'
if matches "$scan" "(^|[[:space:]/])${shells}[[:space:]]+(-[[:alnum:]]+[[:space:]]+)*-[[:alnum:]]*c[[:space:]]+[\"']?${subst_re}"; then
  block "curl/wget output run by a shell via -c \"\$(…)\""
fi

# --- Per-command checks -----------------------------------------------------

# True when an rm operand names root or home itself (optionally with a
# trailing /, /. or /*), not something beneath it.
is_root_or_home() {
  local t="$1"
  t="${t%/\*}"
  while [[ "$t" != "/" && ("$t" == */ || "$t" == */.) ]]; do
    t="${t%/}"
    t="${t%/.}"
  done
  # shellcheck disable=SC2016 # matching the literal, unexpanded token
  case "$t" in
  "" | / | "~" | '$HOME') return 0 ;;
  esac
  [[ "$(lower "$t")" == "$home_lc" ]]
}

check_rm() {
  local has_r=0 has_f=0 end_opts=0 tok danger=0
  for tok in "$@"; do
    if [[ $end_opts -eq 0 ]]; then
      case "$tok" in
      --) end_opts=1; continue ;;
      --recursive) has_r=1; continue ;;
      --force) has_f=1; continue ;;
      --*) continue ;;
      -*)
        [[ "$tok" == *[rR]* ]] && has_r=1
        [[ "$tok" == *f* ]] && has_f=1
        continue
        ;;
      esac
    fi
    is_root_or_home "$tok" && danger=1
  done
  if [[ $has_r -eq 1 && $has_f -eq 1 && $danger -eq 1 ]]; then
    block "rm -rf against root or home directory"
  fi
}

check_dd() {
  local tok
  for tok in "$@"; do
    case "$tok" in
    of=/dev/null | of=/dev/zero | of=/dev/stdout | of=/dev/stderr | of=/dev/fd/*) ;;
    of=/dev/*) block "dd writing to a device node" ;;
    esac
  done
}

check_diskutil() {
  case "$(lower "${1:-}")" in
  erase* | zerodisk | secureerase | partitiondisk) block "diskutil ${1} wipes a disk or volume" ;;
  esac
}

is_protected() {
  local ref="${1#+}"
  ref="${ref#refs/heads/}"
  case "$ref" in
  main | master | release | production | prod) return 0 ;;
  esac
  return 1
}

check_push() {
  local force=0 all=0 delete=0 tok dst positional=0 skip=0 named=0
  local -a refspecs=()
  for tok in "$@"; do
    if [[ $skip -eq 1 ]]; then
      skip=0
      continue
    fi
    case "$tok" in
    -f | --force | --force-with-lease*) force=1 ;;
    --all | --mirror) all=1 ;;
    -d | --delete) delete=1 ;;
    -o | --push-option | --repo | --receive-pack | --exec) skip=1 ;;
    --*) ;;
    -*)
      [[ "$tok" == *f* ]] && force=1
      [[ "$tok" == *d* ]] && delete=1
      ;;
    *)
      positional=$((positional + 1))
      # First positional is the remote; the rest are refspecs.
      [[ $positional -ge 2 ]] && refspecs+=("$tok")
      ;;
    esac
  done

  if [[ ${#refspecs[@]} -gt 0 ]]; then
    for tok in "${refspecs[@]}"; do
      named=1
      dst="${tok##*:}"
      [[ "$tok" == +* ]] && is_protected "$dst" && block "force-push (+refspec) to a protected branch"
      [[ "$tok" == :* ]] && is_protected "$dst" && block "deleting a protected branch (:refspec)"
      [[ "$dst" == HEAD ]] && dst="$(git branch --show-current 2>/dev/null || true)"
      [[ $force -eq 1 ]] && is_protected "$dst" && block "force-push to a protected branch"
      [[ $delete -eq 1 ]] && is_protected "$dst" && block "deleting a protected branch"
    done
  fi

  [[ $force -eq 1 ]] || return 0
  [[ $all -eq 1 ]] && block "force-push with --all/--mirror includes protected branches"
  if [[ $named -eq 0 ]]; then
    dst="$(git branch --show-current 2>/dev/null || true)"
    is_protected "$dst" && block "force-push while a protected branch is checked out"
  fi
  return 0
}

# Quotes removed, ${VAR}/${VAR:?…}/${VAR:-…} → $VAR (so braces can delimit
# groups), then one simple command per line.
segments="$(printf '%s' "$scan" | tr -d "\"'" | perl -pe 's/\$\{(\w+)(?::?[-?=+][^}]*)?\}/\$$1/g; s/\|\||&&|[;|&(){}`]|\$\(/\n/g')"

while IFS= read -r seg; do
  # Not ${seg//[[:space:]]/}: quadratic in bash 3.2 on long segments.
  [[ "$seg" == *[![:space:]]* ]] || continue
  set -f
  # shellcheck disable=SC2206 # deliberate word split; globbing is off
  toks=($seg)
  set +f
  n=${#toks[@]}
  # bash 3.2 arrays are lists: indexing walks from the start, so iterate with
  # `for` and only index or slice once a checked word turns up. $i is the
  # index of the token after $tok.
  i=0
  for tok in "${toks[@]}"; do
    i=$((i + 1))
    # No command name is this long, and bash 3.2's ${x##*/} is quadratic, so
    # a huge token (a pasted blob) would blow the hook timeout.
    [[ ${#tok} -gt 256 ]] && continue
    # `\rm` bypasses aliases; `/bin/rm` is still rm.
    word="${tok#\\}"
    word="${word##*/}"
    case "$word" in
    rm | dd | diskutil) [[ $i -lt $n ]] || continue ;;
    esac
    case "$word" in
    rm) check_rm "${toks[@]:$i}" ;;
    dd) check_dd "${toks[@]:$i}" ;;
    diskutil) check_diskutil "${toks[@]:$i}" ;;
    mkfs | mkfs.* | newfs_*) block "$word formats a filesystem" ;;
    git)
      # Skip git's own options (-C dir, -c k=v, --no-pager, ...) to find the subcommand.
      j=$i
      while [[ $j -lt $n ]]; do
        case "${toks[$j]}" in
        -C | -c) j=$((j + 2)) ;;
        -*) j=$((j + 1)) ;;
        *) break ;;
        esac
      done
      if [[ $j -lt $n && "${toks[$j]}" == push ]]; then
        args=("${toks[@]:$((j + 1))}")
        if [[ ${#args[@]} -gt 0 ]]; then
          check_push "${args[@]}"
        else
          check_push
        fi
      fi
      ;;
    esac
  done
done < <(printf '%s\n' "$segments")

# --- gh must run alone ------------------------------------------------------
# `gh *` is in sandbox.excludedCommands, which applies only when the whole call
# matches: `cd … && gh …`, a pipe, a $(…) substitution, a file redirect or a
# heredoc all keep the call sandboxed. Skipped when the call already opts out
# of the sandbox.

sandbox_off="$(printf '%s' "$payload" | jq -r '.tool_input.dangerouslyDisableSandbox // false')"
if [[ "$sandbox_off" != true ]]; then
  # Unlike $segments, blank quoted strings first so `-m "fix(scope): a && b"`
  # stays one command; a quoted $(…) or backtick still counts as a command.
  # fd duplications like 2>&1 become "R"; any other < or > left over is a
  # redirection (including &> and heredocs).
  strict="$(printf '%s' "$joined" | perl -0777 -ne '
    # One left-to-right \G scan; linear, unlike repeated s/^…// on the rest.
    my $o = "";
    while (/\G(?:(\x27[^\x27]*\x27)|"((?:[^"\\]|\\.)*)"|(\\.)|(.))/gcs) {
      if    (defined $1) { $o .= "Q" }
      elsif (defined $2) { $o .= ($2 =~ /\$\(|`/) ? "Q\nSUBST\n" : "Q" }
      elsif (defined $3) { $o .= "E" }
      else               { $o .= $4 }
    }
    $o =~ s/[0-9]*[<>]&[0-9]*-?(?![\w\/.~\$])/ R /g;
    # Cut each heredoc at its operator: the body is data, not commands.
    $o =~ s/<<.*//s and $o .= " < ";
    $o =~ s/\|\||&&|\|&|[;|&(){}`\n]|\$\(/\n/g;
    print $o;
  ')"

  redirect=0
  [[ "$strict" == *[\<\>]* ]] && redirect=1

  count=0
  has_gh=0
  while IFS= read -r seg; do
    [[ "$seg" == *[![:space:]]* ]] || continue
    count=$((count + 1))
    set -f
    # shellcheck disable=SC2206 # deliberate word split; globbing is off
    toks=($seg)
    set +f
    # Skip shell keywords so `for …; do gh …` still finds `gh`.
    k=0
    while [[ $k -lt ${#toks[@]} ]]; do
      case "${toks[$k]}" in
      do | then | else | elif | if | while | until | time | !) k=$((k + 1)) ;;
      *) break ;;
      esac
    done
    case "${toks[$k]:-}" in
    gh | */gh) has_gh=1 ;;
    esac
  done < <(printf '%s\n' "$strict")

  if [[ $has_gh -eq 1 && ($count -gt 1 || $redirect -eq 1) ]]; then
    block "\`gh\` chained with other commands, a redirect or a heredoc stays sandboxed (excludedCommands needs the whole call to match \`gh *\`), where gh fails TLS verification and can't read its config. Run it as its own Bash call: cd in an earlier call, filter output with --jq/--template instead of a pipe, and write a --body-file in an earlier call instead of a heredoc or redirect."
  fi
fi

exit 0
