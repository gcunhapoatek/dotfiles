#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Bash|Monitor). Blocks:
#   - recursive rm whose target is root, a top-level
#     directory (/Users, /etc, ...), home or an ancestor of it, or a glob
#     directly inside one of those (/*, ~/*, ~/.[!.]*). Operands are
#     normalized first (~, $HOME, //, /./, /..); paths beneath them are fine.
#     `\rm` and `/bin/rm` count as rm
#   - find with -delete or -exec rm whose search root is such a directory
#   - classic fork bomb
#   - disk formatting/wiping: mkfs*, newfs_*, diskutil erase*/zeroDisk/
#     secureErase/partitionDisk/delete{Volume,Container} (any argument
#     position), hdiutil erase*, dd writing to a device node other than
#     /dev/null, /dev/zero, /dev/std* or /dev/fd/*, and `>`, tee or shred
#     into a raw disk node
#   - force-push to protected branches (main/master/release/prod[uction]),
#     including a bare `git push -f` while one of them is checked out, a
#     glob refspec, and `--mirror`
#   - deleting a protected branch via push (`--delete`/`-d`, `:branch`)
#   - curl/wget piped (directly or through other pipe stages, via sudo/env or
#     an absolute path), process-substituted, or `$(…)`-substituted into a
#     shell or script interpreter (`bash -c "$(curl …)"`, `| python3`), or
#     run through `eval "$(curl …)"`
#   - `gh` in a call that sandbox.excludedCommands won't match: chained with
#     other commands, or with a file redirect or heredoc (an exclusion such as
#     `gh pr *` only applies when the whole call matches it; sandboxed gh
#     fails TLS verification and can't read its config)
# Exits 2 (blocks tool call) and prints reason on stderr.
#
# Known limits (static analysis of one command): relative rm targets (`rm -rf .`
# after a `cd`), `xargs rm` fed from stdin, variables assigned outside this
# command, and download-to-file-then-run. `NAME=value` earlier in the same
# command is resolved for rm/find operands.
#
# Backslash-newline continuations are joined first. Checks then run against a
# copy of the command with heredoc bodies stripped, so dangerous tokens inside
# commit messages or other `<<EOF` data don't false-positive — unless the
# heredoc feeds a shell interpreter, in which case the body is the script and
# is scanned. Quoted text that is data (a -m/--body/--title argument, or
# anything quoted in echo/printf) is blanked; other quoted strings are kept
# with the quotes removed, so `bash -c "rm -rf /"` is still caught. The rm, dd, disk and git push checks
# run per simple command (split on ; && || | & newlines and subshell
# delimiters) so flags from one command don't leak into another.
#
# Must stay bash 3.2 compatible: macOS /bin/bash is what `env bash` resolves to.

set -euo pipefail
# Only exit 2 blocks. Map any internal failure (bad payload, missing jq, a
# crashed helper) to it so the call fails closed even without onFailure.
trap 'echo "pre-tool-use.sh: internal error, failing closed" >&2; exit 2' ERR

payload="$(cat)"
cmd="$(printf '%s' "$payload" | jq -r '.tool_input.command // empty')"
[[ -z "$cmd" ]] && exit 0

shells='(sh|bash|zsh|ksh|fish|dash)'
interps='(sh|bash|zsh|ksh|fish|dash|python[0-9.]*|perl|ruby|node|deno|bun|php|lua|pwsh|osascript|Rscript)'

# matches TEXT ERE — true when any line of TEXT matches (grep -E semantics).
# perl slurps all input before deciding, so `printf | …` can't SIGPIPE under
# pipefail, and there's no here-string temp file to fail on an unwritable
# TMPDIR; either would turn a match into a silent pass.
#
# perl exits 0 (match) or 1 (no match); anything else means the regex engine
# itself failed, which must not read as "no match" and let a command through.
matches() {
  local rc=0
  printf '%s' "$1" | perl -e 'my $re = shift; local $/; my $in = <STDIN> // "";
    for (split /\n/, $in) { exit 0 if /$re/ } exit 1' "$2" || rc=$?
  if [[ $rc -gt 1 ]]; then
    echo "pre-tool-use.sh: regex engine failed (exit $rc), failing closed" >&2
    exit 2
  fi
  return "$rc"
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
  # Strip from the raw command: a body line ending in a backslash would
  # otherwise join with its terminator and leave the heredoc unstripped.
  scan="$(printf '%s' "$cmd" | perl -0777 -pe '
    s/<<-?\s*([\x27"]?)(\w+)\1[^\n]*\n.*?\n\s*\2\s*(\n|\z)//smg;
    s/\\\n//g;
  ' 2>/dev/null)" || scan="$joined"
fi

# Blank quoted text that is data, not a command: the argument of a message-style
# flag (-m, --body, --title, ...) or anything quoted in an echo/printf. Other
# quoted strings stay, since they may be a real argument (`git push -f origin
# "main"`) or code (`bash -c "..."`, `ssh host "..."`).
data_re='(?:^|\s)(?:-[a-zA-Z]*m|-[tb]|--(?:message|body|title|notes|subject|description|comment|reason))(?:=|\s*)$|^\s*(?:echo|printf)\s'
scan="$(printf '%s' "$scan" | DATA_RE="$data_re" perl -0777 -ne '
  my $data = qr/$ENV{DATA_RE}/; my ($o, $seg) = ("", "");
  while (/\G(?:(\x27[^\x27]*\x27)|("(?:[^"\\]|\\.)*")|(\\.)|(.))/gcs) {
    my ($sq, $dq, $esc, $ch) = ($1, $2, $3, $4);
    my $c;
    if    (defined $sq)  { $c = $seg =~ $data ? "Q" : $sq }
    elsif (defined $dq)  { $c = ($seg =~ $data && $dq !~ /\$\(|`/) ? "Q" : $dq }
    elsif (defined $esc) { $c = $esc }
    else                 { $c = $ch }
    $o .= $c;
    $seg = (defined $ch && $ch =~ /[;&|\n(){}`]/) ? "" : $seg . $c;
  }
  print $o;
' 2>/dev/null)" || scan="$joined"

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

# A shell redirect into a raw disk node overwrites it like dd would.
if matches "$scan" '>[[:space:]]*/dev/(r?disk[0-9]|sd[a-z]|nvme[0-9])'; then
  block "redirect into a device node"
fi

# curl/wget, then any pipe stages, then a shell — optionally behind wrappers
# (sudo/env/xargs/..., their flags, flag arguments and VAR=val), a subshell
# paren or an absolute path. Quoted strings in the fetch part may contain
# `&`, `;` or `|` (URL query strings); a lone quote (the tail of `"$(curl …)"`)
# is tolerated. \x27 is a single quote. The interpreter
# may be followed by whitespace, end of line or a shell metacharacter.
fetch='(curl|wget)[[:space:]]([^|;&\x27"]|\x27[^\x27]*\x27|"[^"]*"|[\x27"])*(\|[^|;&]+)*'
wrappers='(sudo|env|xargs|command|nice|nohup|busybox|exec|time)'
wrapper_args='([[:space:]]+(-[^[:space:]|]*[[:space:]]+[^-[:space:]|][^[:space:]|]*|-[^[:space:]|]*|[A-Za-z_][A-Za-z0-9_]*=[^[:space:]|]*))*'
shell_cmd="(${wrappers}${wrapper_args}[[:space:]]+)*(\\(?[[:space:]]*)?([^|[:space:]]*/)?${interps}"
shell_end='([[:space:];&|)}<>"\x27-]|$)'
if matches "$scan" "${fetch}\|[[:space:]]*${shell_cmd}${shell_end}"; then
  block "curl/wget piped into a shell or script interpreter"
fi
if matches "$scan" "(^|[[:space:]])(${interps}|source|\.)[[:space:]]+<\([[:space:]]*(curl|wget)[[:space:]]"; then
  block "curl/wget process-substituted into an interpreter"
fi
# shellcheck disable=SC2016 # matching a literal $( or backtick
subst_re='(\$\(|`)[[:space:]]*(curl|wget)[[:space:]]'
if matches "$scan" "(^|[[:space:]/])${interps}[[:space:]]+(-[[:alnum:]]+[[:space:]]+)*-[[:alnum:]]*[ce][[:space:]]+[\"']?${subst_re}"; then
  block "curl/wget output run by an interpreter via -c/-e \"\$(…)\""
fi
if matches "$scan" "(^|[[:space:];&|(])eval[[:space:]]+[\"']?${subst_re}"; then
  block "curl/wget output run through eval"
fi

# --- Per-command checks -----------------------------------------------------

# Sets NORM to an absolute operand with ~ and $HOME expanded and //, /./ and
# /.. segments collapsed. Relative operands pass through unchanged. Long
# operands are left alone: bash 3.2 string ops are quadratic.
normalize_path() {
  local p="$1" rest seg out="" name ref
  NORM="$p"
  [[ ${#p} -gt 1024 ]] && return 0
  # `$name` or `$name/...` set earlier in this command (see record_assignment).
  if [[ "$p" =~ ^\$([A-Za-z_][A-Za-z0-9_]*)(/.*)?$ ]]; then
    name="${BASH_REMATCH[1]}"
    ref="assigned_$name"
    [[ -n "${!ref+x}" ]] && p="${!ref}${BASH_REMATCH[2]}"
  fi
  # shellcheck disable=SC2016,SC2088 # matching the literal, unexpanded token
  case "$p" in
  "~" | "~/"*) p="${HOME%/}${p#\~}" ;;
  '$HOME' | '$HOME/'*) p="${HOME%/}${p#\$HOME}" ;;
  esac
  [[ "$p" == /* ]] || return 0
  rest="${p#/}"
  while [[ -n "$rest" ]]; do
    seg="${rest%%/*}"
    if [[ "$rest" == */* ]]; then rest="${rest#*/}"; else rest=""; fi
    case "$seg" in
    "" | .) ;;
    ..) out="${out%/*}" ;;
    *) out="$out/$seg" ;;
    esac
  done
  NORM="${out:-/}"
}

# record_assignment NAME VALUE — remember `NAME=VALUE` from this command so a
# later `rm -rf "$NAME"` is checked against the real target. Names of variables
# never assigned here stay unresolved and pass (the sandbox is the backstop).
record_assignment() {
  printf -v "assigned_$1" '%s' "$2"
}

# True for /, any top-level directory, /private/{var,etc,tmp}, and home or
# one of its ancestors.
is_protected_dir() {
  local n="$1"
  [[ "$n" == / || "$n" =~ ^/[^/]+$ || "$n" =~ ^/private/(var|etc|tmp)$ ]] && return 0
  n="$(lower "$n")"
  [[ "$n" == "$home_lc" || "$home_lc" == "$n"/* ]]
}

# True when an rm/find operand is a protected directory itself, or a glob
# directly inside one. Relative operands are never flagged.
is_dangerous_target() {
  # ~root, ~+, ~-: another user's home or the cwd. Unresolvable, so refuse.
  # shellcheck disable=SC2088 # matching the literal, unexpanded token
  [[ "$1" == "~"?* && "$1" != */* ]] && return 0
  normalize_path "$1"
  local n="$NORM" parent
  [[ "$n" == /* ]] || return 1
  is_protected_dir "$n" && return 0
  if [[ "${n##*/}" == *[*?[]* ]]; then
    parent="${n%/*}"
    is_protected_dir "${parent:-/}" && return 0
  fi
  return 1
}

check_rm() {
  local has_r=0 end_opts=0 tok danger=0
  for tok in "$@"; do
    if [[ $end_opts -eq 0 ]]; then
      case "$tok" in
      --) end_opts=1; continue ;;
      --recursive) has_r=1; continue ;;
      --*) continue ;;
      -*)
        [[ "$tok" == *[rR]* ]] && has_r=1
        continue
        ;;
      esac
    fi
    is_dangerous_target "$tok" && danger=1
  done
  if [[ $has_r -eq 1 && $danger -eq 1 ]]; then
    block "recursive rm against root, home or a top-level directory"
  fi
}

check_find() {
  local tok in_roots=1 danger_root=0 destructive=0 in_exec=0
  for tok in "$@"; do
    if [[ $in_roots -eq 1 ]]; then
      case "$tok" in
      -H | -L | -P) continue ;;
      -* | "!" | "(") in_roots=0 ;;
      *)
        is_dangerous_target "$tok" && danger_root=1
        continue
        ;;
      esac
    fi
    case "$tok" in
    -delete) destructive=1 ;;
    -exec | -execdir | -ok | -okdir) in_exec=1 ;;
    rm | */rm) [[ $in_exec -eq 1 ]] && destructive=1 ;;
    esac
  done
  if [[ $danger_root -eq 1 && $destructive -eq 1 ]]; then
    block "find deleting from root, home or a top-level directory; use a narrower root"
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

# Any argument counts, not just the first: `diskutil -v eraseDisk …` and
# `diskutil apfs deleteVolume …` put the verb later.
check_diskutil() {
  local arg
  for arg in "$@"; do
    case "$(lower "$arg")" in
    erase* | zerodisk | secureerase | partitiondisk | deletevolume | deletecontainer)
      block "diskutil ${arg} wipes a disk or volume"
      ;;
    esac
  done
}

check_hdiutil() {
  local arg
  for arg in "$@"; do
    [[ "$(lower "$arg")" == erase* ]] && block "hdiutil ${arg} wipes a disk image or device"
  done
  return 0
}

# check_device_writer CMD ARG... — tee/shred writing to a raw disk node.
check_device_writer() {
  local cmd="$1" arg
  shift
  for arg in "$@"; do
    case "$arg" in
    /dev/disk* | /dev/rdisk* | /dev/sd* | /dev/nvme*) block "$cmd writing to a device node" ;;
    esac
  done
  return 0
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
    --all) all=1 ;;
    --mirror) all=1; force=1 ;; # mirror overwrites and deletes remote refs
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
      if [[ ( $force -eq 1 || "$tok" == +* ) && "$dst" == *[*?[]* ]]; then
        block "forced push with a glob refspec can overwrite protected branches"
      fi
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
    if [[ "$tok" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
      record_assignment "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
      continue
    fi
    # No command name is this long, and bash 3.2's ${x##*/} is quadratic, so
    # a huge token (a pasted blob) would blow the hook timeout.
    [[ ${#tok} -gt 256 ]] && continue
    # `\rm` bypasses aliases; `/bin/rm` is still rm.
    word="${tok#\\}"
    word="${word##*/}"
    case "$word" in
    rm | dd | diskutil | hdiutil | tee | shred | find) [[ $i -lt $n ]] || continue ;;
    esac
    case "$word" in
    rm) check_rm "${toks[@]:$i}" ;;
    find) check_find "${toks[@]:$i}" ;;
    dd) check_dd "${toks[@]:$i}" ;;
    diskutil) check_diskutil "${toks[@]:$i}" ;;
    hdiutil) check_hdiutil "${toks[@]:$i}" ;;
    tee | shred) check_device_writer "$word" "${toks[@]:$i}" ;;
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
# The `gh <subcommand> *` entries in sandbox.excludedCommands apply only when
# the whole call matches: `cd … && gh …`, a pipe, a $(…) substitution, a file redirect or a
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
    block "\`gh\` chained with other commands, a redirect or a heredoc stays sandboxed (excludedCommands needs the whole call to match \`gh <subcommand> *\`), where gh fails TLS verification and can't read its config. Run it as its own Bash call: cd in an earlier call, filter output with --jq/--template instead of a pipe, and write a --body-file in an earlier call instead of a heredoc or redirect."
  fi
fi

exit 0
