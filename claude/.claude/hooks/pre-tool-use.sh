#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Bash|Monitor). Blocks:
#   - force-push to protected branches (main/master/release/prod[uction]),
#     including a bare `git push -f` while one of them is checked out, a
#     forced or pruning glob refspec, and `--mirror`
#   - a forced refspec written with a variable, and a forced push whose
#     checked-out branch can't be determined
#   - deleting a protected branch via push (`--delete`/`-d`, `:branch`)
# Exits 2 (blocks tool call) and prints reason on stderr.
#
# This is a hook rather than a permission rule because rules match the command
# text, so `git -C . push` or `bash -c "git push -f"` would slip past them.
# It is a guardrail against mistakes, not a security boundary: scripts and git
# aliases get past text matching, so enforcement belongs in server-side branch
# protection. Cover plausible typing, not every bypass.
#
# Checks run against a copy of the command with heredoc bodies stripped, so a
# push mentioned in a commit message or other `<<EOF` data doesn't
# false-positive — unless the heredoc feeds a shell interpreter, in which case
# the body is the script and is scanned. That copy also drops comments and
# backslash-newline continuations. Quoted text that is data (a -m/--body/--title
# argument, or anything quoted in echo/printf/grep/rg/git grep) is blanked; other quoted
# strings are kept with the quotes removed, so `bash -c "git push -f"` is still
# caught. The check runs per simple command (split on ; && || | & newlines,
# subshells and substitutions) so flags from one command don't leak into
# another. `cd` and `git -C` are followed to find which repository's branch is
# checked out.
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

# Most commands never mention a push; skip the parsing so a large one can't run
# into the hook timeout. Quotes and backslashes go first: `"pu"sh` is a push.
matches "$(printf '%s' "$cmd" | tr -d "\\\\\"'\n")" 'push' || exit 0

# Join backslash-newline continuations so `git push \⏎ -f` reads as one command.
joined="$(printf '%s' "$cmd" | perl -0777 -pe 's/\\\n//g')"

# A heredoc fed to a shell (`bash <<EOF`, `<<EOF … | sh`) carries the script
# itself, so keep its body. Otherwise strip heredoc bodies (<<DELIM … DELIM,
# including <<'DELIM', <<"DELIM", and <<-DELIM with tab-indented terminators).
# Both work on the raw command: a comment or a heredoc body line ending in a
# backslash would otherwise swallow the line after it. The rest of the opener
# line stays, continuations included: a push after `<<EOF &&` is still a command.
heredoc_to_shell_re="(^|[[:space:];&|(/])${shells}([[:space:]][^|;&]*)?<<|<<-?[[:space:]]*[\"']?[[:alnum:]_]+[\"']?[^|]*\|[[:space:]]*([^|[:space:]]*/)?${shells}([[:space:]]|$)"
if matches "$joined" "$heredoc_to_shell_re"; then
  scan="$cmd"
else
  scan="$(printf '%s' "$cmd" | perl -0777 -pe '
    s/<<-?\s*([\x27"]?)(\w+)\1((?:\\\n|[^\n])*)\n.*?\n\s*\2\s*(\n|\z)/$3\n/smg;
  ' 2>/dev/null)" || scan="$joined"
fi

# Drop comments and continuations, and blank quoted text that is data, not a
# command: the argument of a message-style flag (-m, --body, --title, ...) or
# anything quoted in an echo/printf/grep/rg. Other quoted strings stay, since
# they may be a real argument (`git push -f origin "main"`) or code
# (`bash -c "..."`, `ssh host "..."`).
data_cmd_re='^\s*(?:echo|printf|grep|rg|git(?:\s+-C\s+\S+)?\s+grep)\s'
data_flag_re='(?:^|\s)(?:-[a-zA-Z]*m|-[tb]|--(?:message|body|title|notes|subject|description|comment|reason|grep))(?:=|\s*)$'
scan="$(printf '%s' "$scan" | CMD_RE="$data_cmd_re" FLAG_RE="$data_flag_re" perl -0777 -ne '
  my ($data_cmd, $data_flag) = (qr/$ENV{CMD_RE}/, qr/$ENV{FLAG_RE}/);
  # $bound: a "#" here would start a comment.
  my ($o, $seg, $is_data_cmd, $bound) = ("", "", undef, 1);
  while (/\G(?:(\x27[^\x27]*\x27)|("(?:[^"\\]++|\\.)*+")|(\\.)|(.))/gcs) {
    my ($sq, $dq, $esc, $ch) = ($1, $2, $3, $4);
    if (defined $ch && $ch eq "#" && $bound) { /\G[^\n]*/gc; next }
    next if defined $esc && $esc eq "\\\n";
    my $c = defined $esc ? $esc : $ch;
    if (defined $sq || defined $dq) {
      # Decided once per segment: rescanning it at every quote is quadratic.
      $is_data_cmd = $seg =~ $data_cmd ? 1 : 0
        if !defined $is_data_cmd && $seg =~ /^\s*\S+\s/;
      my $data = $is_data_cmd || substr($seg, -64) =~ $data_flag;
      $c = defined $sq ? $sq : $dq;
      $c =~ s/\\\n//g;
      $c = "Q" if $data && (defined $sq || $c !~ /\$\(|`/);
    }
    $o .= $c;
    if (defined $ch && $ch =~ /[;&|\n(){}`]/) { ($seg, $is_data_cmd) = ("", undef) }
    else { $seg .= $c }
    $bound = defined $ch && $ch =~ /[\s;&|()]/;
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

# join_dir BASE PATH — PATH as seen from BASE, or "?" when text alone can't say.
join_dir() {
  case "$2" in
  *[\$\`*?[]* | -) echo '?' ;;
  "~" | "~/"*) echo "$HOME${2#\~}" ;;
  /*) echo "$2" ;;
  *) if [[ "$1" == '?' ]]; then echo '?'; else echo "$1/$2"; fi ;;
  esac
}

# Sets $branch to what is checked out in $repo_dir ("" when detached).
read_branch() {
  branch="$(git -C "$repo_dir" branch --show-current 2>/dev/null)" ||
    block "can't tell which branch is checked out for this forced push; name the branch explicitly"
}

# cwd_after_cd ARGS... — updates $cwd for a `cd`/`pushd`.
cwd_after_cd() {
  local tok
  local -a dirs=()
  for tok in "$@"; do
    case "$tok" in
    -L | -P | -e | -- | *[\<\>]*) ;;
    *) dirs+=("${tok//$sp/ }") ;;
    esac
  done
  case ${#dirs[@]} in
  0) cwd="$HOME" ;;
  1) cwd="$(join_dir "$cwd" "${dirs[0]}")" ;;
  *) cwd='?' ;; # an unquoted path that splits into several words
  esac
}

# check_push ARGS... — the arguments of one `git push`, run in $repo_dir.
check_push() {
  local force=0 all=0 delete=0 prune=0 tok dst flags positional=0 skip=0 named=0
  local -a refspecs=()
  for tok in "$@"; do
    if [[ $skip -eq 1 ]]; then
      skip=0
      continue
    fi
    case "$tok" in
    # git accepts any unambiguous abbreviation of a long option.
    -f | --force | --force-w*) force=1 ;;
    --al | --all) all=1 ;;
    --mi | --mir | --mirr | --mirro | --mirror) all=1; force=1 ;; # overwrites and deletes
    --pru | --prun | --prune) prune=1 ;;
    -d | --de | --del | --dele | --delet | --delete) delete=1 ;;
    -o | --push-option | --repo | --receive-pack | --exec) skip=1 ;;
    --tags) named=1 ;; # pushes tags only, not the checked-out branch
    --*) ;;
    -*)
      flags="${tok%%o*}" # what follows -o is its value
      [[ "$flags" == *f* ]] && force=1
      [[ "$flags" == *d* ]] && delete=1
      [[ "$tok" == "${flags}o" ]] && skip=1
      ;;
    # Redirections are not refspecs; a bare operator also takes the next word.
    '>' | '>>' | '<' | [0-9]'>' | [0-9]'>>') skip=1 ;;
    *[\<\>]*) ;;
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
      if [[ $force -eq 1 || "$tok" == +* ]]; then
        [[ "$tok" == *\$* ]] && block "forced push to a variable refspec; write the literal branch name"
        [[ "$dst" == *[*?[]* ]] && block "forced push with a glob refspec can overwrite protected branches"
      fi
      [[ $prune -eq 1 && "$dst" == *[*?[]* ]] && block "push --prune with a glob refspec can delete protected branches"
      if [[ "$dst" == HEAD || "$dst" == @ ]] && [[ $force -eq 1 || $delete -eq 1 || "$tok" == [+:]* ]]; then
        read_branch
        dst="$branch"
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
    read_branch
    is_protected "$branch" && block "force-push while a protected branch is checked out"
  fi
  return 0
}

# One simple command per line, with quotes removed. A perl scanner, not a split
# on metacharacters, so that:
#   - a substitution leaves $SUB in its command, and its body comes separately
#   - a quoted string stays one word, its whitespace masked as \002. One that
#     mentions push is also scanned as code (`bash -c "..."`).
#   - subshell and substitution bodies sit between \003( and \003) lines, and
#     a command next to a pipe or before `&` starts with \003|
#   - `2>&1` and `&>file` are redirections, not separators
segments="$(printf '%s' "$scan" | perl -0777 -ne '
  my @out;

  sub code { my ($c) = @_; pos($c) = 0; parse(\$c, "") }

  sub body {
    my ($t, $end) = @_;
    push @out, "\x03(";
    parse($t, $end);
    push @out, "\x03)";
  }

  sub word {
    my ($s) = @_;
    (my $flat = $s) =~ tr/"\x27\\//d;
    if ($s =~ /\s/ && $flat =~ /push/) {
      push @out, "\x03(";
      code($s);
      push @out, "\x03)";
    }
    $s =~ s/\s/\x02/g;
    return $s;
  }

  sub double_quoted {
    my ($t) = @_;
    my $s = "";
    while (pos($$t) < length $$t) {
      if ($$t =~ /\G"/gc) { last }
      if ($$t =~ /\G\\([\\"\$`])/gc) { $s .= $1 }
      elsif ($$t =~ /\G\$\(/gc) { body($t, ")"); $s .= "\$SUB" }
      elsif ($$t =~ /\G`/gc) { body($t, "`"); $s .= "\$SUB" }
      elsif ($$t =~ /\G([^"\\\$`]+)/gc || $$t =~ /\G(.)/sgc) { $s .= $1 }
    }
    return $s;
  }

  sub parse {
    my ($t, $end) = @_;
    my ($seg, $prev) = ("", "");
    my $flush = sub {
      my ($sep) = @_;
      if ($seg !~ /\S/) {
        $prev = $sep if $sep ne "\n";
      } else {
        my $piped = $prev eq "|" || $sep eq "|" || $sep eq "&";
        push @out, ($piped ? "\x03|" : "") . $seg;
        $prev = $sep;
      }
      $seg = "";
    };
    while (pos($$t) < length $$t) {
      if ($end ne "" && $$t =~ /\G\Q$end\E/gc) { last }
      if ($$t =~ /\G(?:\$|[<>])\(/gc) { body($t, ")"); $seg .= "\$SUB" }
      elsif ($$t =~ /\G`/gc) { body($t, "`"); $seg .= "\$SUB" }
      elsif ($$t =~ /\G\(/gc) { $flush->(";"); body($t, ")"); $prev = "" }
      elsif ($$t =~ /\G\x27([^\x27]*)\x27/gc) { $seg .= word($1) }
      elsif ($$t =~ /\G"/gc) { $seg .= word(double_quoted($t)) }
      elsif ($$t =~ /\G\x27/gc) { }
      elsif ($$t =~ /\G\\(.)/sgc) {
        my $c = $1;
        $seg .= $c =~ /\s/ ? "\x02" : $c =~ /["\x27]/ ? "\\" : "\\$c";
      }
      elsif ($$t =~ /\G(&>>?|>>|<<<?|[<>]&|>\||[<>])/gc) {
        my $op = $1;
        $op =~ s/^&|\|$//;
        $op = ">" if $op eq ">&" && $$t !~ /\G(?=[\d-])/;
        # Keep `main>log` two words; only digits (a descriptor) may touch.
        $seg .= " " if substr($seg, -8) !~ /(?:^|\s)\d*$/;
        $seg .= $op;
      }
      elsif ($$t =~ /\G(\|\||&&|;;|\|&|[;|&\n{})])/gc) {
        my $sep = $1;
        $flush->($sep eq "|&" ? "|" : $sep =~ /^(?:\||&|\n)$/ ? $sep : ";");
      }
      elsif ($$t =~ /\G([^\$`()\x27"\\&<>;|\n{}]+)/gc || $$t =~ /\G(.)/sgc) {
        $seg .= $1;
      }
    }
    $flush->(";");
  }

  tr/\x02\x03//d;
  s/\$\{(\w+)(?::?[-?=+][^}\$`]*)?\}/\$$1/g;
  code($_);
  print join("\n", @out);
')"

cwd=.
sp=$'\002' # a space inside a quoted word
saved=()
depth=0
while IFS= read -r seg; do
  case "$seg" in
  $'\003(')
    saved[depth]="$cwd"
    depth=$((depth + 1))
    continue
    ;;
  $'\003)')
    depth=$((depth - 1))
    cwd="${saved[depth]}"
    continue
    ;;
  esac
  piped=0
  if [[ "$seg" == $'\003|'* ]]; then
    piped=1
    seg="${seg:2}"
  fi
  # Not ${seg//[[:space:]]/}: quadratic in bash 3.2 on long segments.
  [[ "$seg" == *[![:space:]]* ]] || continue
  set -f
  # shellcheck disable=SC2206 # deliberate word split; globbing is off
  toks=($seg)
  set +f
  n=${#toks[@]}
  first=0
  while [[ $first -lt $n ]]; do
    case "${toks[$first]}" in
    then | do | else | builtin | command | !) first=$((first + 1)) ;;
    *) break ;;
    esac
  done
  # A `cd` next to a pipe or before `&` moves only its own subshell.
  if [[ $first -lt $n && $piped -eq 0 ]]; then
    case "${toks[$first]}" in
    cd | pushd) cwd_after_cd "${toks[@]:$((first + 1))}" ;;
    popd) cwd='?' ;;
    esac
  fi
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
    repo_dir="$cwd"
    while [[ $j -lt $n ]]; do
      case "${toks[$j]}" in
      -C)
        dir="${toks[$((j + 1))]:-}"
        repo_dir="$(join_dir "$repo_dir" "${dir//$sp/ }")"
        j=$((j + 2))
        ;;
      --git-dir | --work-tree)
        repo_dir='?'
        j=$((j + 2))
        ;;
      --git-dir=* | --work-tree=*)
        repo_dir='?'
        j=$((j + 1))
        ;;
      -c) j=$((j + 2)) ;;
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
