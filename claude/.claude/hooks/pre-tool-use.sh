#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Bash|Monitor). Blocks:
#   - force-push to protected branches (main/master/release/prod[uction]),
#     including a bare `git push -f` while one of them is checked out, a
#     glob refspec, and `--mirror`
#   - deleting a protected branch via push (`--delete`/`-d`, `:branch`)
# Exits 2 (blocks tool call) and prints reason on stderr.
#
# This is a hook rather than a permission rule because rules match the command
# text, so `git -C . push` or `bash -c "git push -f"` would slip past them.
# It is a guardrail against mistakes, not a security boundary: variables and git
# aliases get past text matching, so enforcement belongs in server-side branch
# protection. Cover plausible typing, not every bypass.
#
# Backslash-newline continuations are joined first. Checks then run against a
# copy of the command with heredoc bodies stripped, so a push mentioned in a
# commit message or other `<<EOF` data doesn't false-positive — unless the
# heredoc feeds a shell interpreter, in which case the body is the script and
# is scanned. Quoted text that is data (a -m/--body/--title argument, or
# anything quoted in echo/printf) is blanked; other quoted strings are kept
# with the quotes removed, so `bash -c "git push -f"` is still caught. The
# check runs per simple command (split on ; && || | & newlines and subshell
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

# Join backslash-newline continuations so `git push \⏎ -f` reads as one command.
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

is_protected() {
  local ref="${1#+}"
  ref="${ref#refs/}"
  ref="${ref#heads/}"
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
      dst="${dst#+}"
      [[ "$dst" == HEAD || "$dst" == @ ]] && dst="$(git branch --show-current 2>/dev/null || true)"
      if [[ ( $force -eq 1 || "$tok" == +* ) && "$dst" == *[*?[]* ]]; then
        block "forced push with a glob refspec can overwrite protected branches"
      fi
      [[ "$tok" == +* ]] && is_protected "$dst" && block "force-push (+refspec) to a protected branch"
      [[ "$tok" == :* ]] && is_protected "$dst" && block "deleting a protected branch (:refspec)"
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
  # `for` and only index or slice once `git` turns up. $i is the index of the
  # token after $tok.
  i=0
  for tok in "${toks[@]}"; do
    i=$((i + 1))
    # No command name is this long, and bash 3.2's ${x##*/} is quadratic, so
    # a huge token (a pasted blob) would blow the hook timeout.
    [[ ${#tok} -gt 256 ]] && continue
    # `\git` bypasses aliases; `/usr/bin/git` is still git.
    word="${tok#\\}"
    [[ "${word##*/}" == git ]] || continue
    # Skip git's own options (-C dir, -c k=v, --no-pager, ...) to find the subcommand.
    j=$i
    while [[ $j -lt $n ]]; do
      case "${toks[$j]}" in
      -C | -c | --git-dir | --work-tree) j=$((j + 2)) ;;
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
  done
done < <(printf '%s\n' "$segments")

exit 0
