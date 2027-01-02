#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Bash|Monitor). Blocks:
#   - force-push to protected branches (main/master/release/prod[uction]),
#     including a bare `git push -f` while one of them is checked out, a
#     forced or pruning glob refspec, and `--mirror`
#   - a forced matching refspec (`:`), and a forced refspec written with a
#     variable or a brace expansion
#   - a forced push whose checked-out branch can't be determined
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
# false-positive — unless a shell reads the body, which is then scanned as code.
# That copy also drops comments and backslash-newline continuations. Quoted text
# that is data (a message-style argument, or anything quoted in
# echo/printf/grep/rg/git grep that isn't piped into a shell) is blanked; other
# quoted strings are kept with the quotes removed, so `bash -c "git push -f"` is
# still caught. The check runs per simple command (split on ; && || | & newlines,
# subshells and substitutions) so flags from one command don't leak into
# another. `cd`, `git -C` and `git switch`/`checkout` are followed to find which
# branch is checked out.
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

# Strip heredoc bodies, unless a shell reads them. A scanner rather than a
# regex, so that `<<EOF` inside quotes, a comment or arithmetic hides nothing.
# It works on the raw command: a comment or a body line ending in a backslash
# would otherwise swallow the line after it. `$(...)` in an unquoted body still
# runs, so it is kept.
scan="$(printf '%s' "$cmd" | SHELLS="$shells" perl -0777 -ne '
  our $in = $_;
  my $sh = qr/$ENV{SHELLS}/;

  sub shell_reads {
    my ($before, $after) = @_;
    $before =~ s/[<>]&|&>/>/g; # `2>&1` does not end the command
    return $before =~ m{(?:^|[\s;&|(/])$sh(?:\s[^|;&]*)?$}
      || $after =~ m{\|&?\s*(?:(?:sudo|env)\s+)?(?:[^|\s]*/)?$sh(?:[\s;&|)<>]|$)};
  }

  sub arithmetic {
    my ($s, $depth) = ("", 2);
    while ($depth && $in =~ /\G([^()]*)([()])/gc) {
      $s .= "$1$2";
      $depth += $2 eq "(" ? 1 : -1;
    }
    return $s;
  }

  sub substitutions {
    local $in = shift;
    my $r = "";
    pos($in) = 0;
    while (pos($in) < length $in) {
      if ($in =~ /\G(?:\\.|\$\(\()/sgc) { }
      elsif ($in =~ /\G\$\(/gc) { $r .= "\$(" . code(")", "") . "\n" }
      elsif ($in =~ /\G(`[^`]*`)/gc) { $r .= "$1\n" }
      else { $in =~ /\G(?:[^\\\$`]+|.)/sgc }
    }
    return $r;
  }

  # Called just after the newline that ends the opener line.
  sub bodies {
    my ($out, $pending, $end) = @_;
    my $newline = length($$out) - 1;
    for my $h (@$pending) {
      my $start = pos($in);
      my $indent = $h->{dash} ? "\\t*" : "";
      my $tail = $end eq ")" ? "(?=\\)|\\n|\\z)" : "(?=\\n|\\z)";
      last unless $in =~ /\G(.*?)^$indent\Q$h->{delim}\E$tail\n?/msgc;
      my $body = $1;
      my $text = substr($in, $start, pos($in) - $start);
      my $from = $h->{at} + $h->{len};
      my $after = $from < $newline ? substr($$out, $from, $newline - $from) : "";
      if (shell_reads($h->{before}, $after)) {
        $$out .= $text;
      } else {
        substr($$out, $h->{at}, $h->{len}) = " " x $h->{len};
        $$out .= substitutions($body) unless $h->{quoted};
      }
    }
    @$pending = ();
  }

  sub double_quoted {
    my ($outer) = @_;
    my $s = "\"";
    while (pos($in) < length $in) {
      if ($in =~ /\G"/gc) { return "$s\"" }
      if ($in =~ /\G(\\.)/sgc) { $s .= $1 }
      elsif ($in =~ /\G\$\(\(/gc) { $s .= "\$((" . arithmetic() }
      elsif ($in =~ /\G\$\(/gc) { $s .= "\$(" . code(")", "$outer\$(") }
      else { $in =~ /\G([^"\\\$]+|.)/sgc; $s .= $1 }
    }
    return $s;
  }

  # $seg is the current simple command, which says who reads a heredoc.
  sub code {
    my ($end, $outer) = @_;
    my ($o, $seg, $depth) = ("", "", 0);
    my @pending;
    while (pos($in) < length $in) {
      if ($in =~ /\G\n/gc) {
        $o .= "\n";
        bodies(\$o, \@pending, $end) if @pending;
        $seg = "";
      }
      elsif ($in =~ /\G(\\.|\$\x27(?:[^\x27\\]|\\.)*\x27?|\x27[^\x27]*\x27?)/sgc) { $o .= $1; $seg .= "Q" }
      elsif ($in =~ /\G"/gc) { $o .= double_quoted(substr($outer . $seg, -256)); $seg .= "Q" }
      elsif ($in =~ /\G(\$?\(\()/gc) { $o .= $1 . arithmetic() }
      elsif ($in =~ /\G(\$\(|[<>]\()/gc) {
        my $open = $1;
        $o .= $open . code(")", substr($outer . $seg, -256) . $open);
        $seg .= "Q";
      }
      elsif ($in =~ /\G\(/gc) { $depth++; $o .= "("; $seg = "" }
      elsif ($in =~ /\G\)/gc) {
        $o .= ")";
        last if $end eq ")" && !$depth;
        $depth--;
        $seg = "";
      }
      elsif (($o eq "" || substr($o, -1) =~ /[\s;&|()]/) && $in =~ /\G(#[^\n]*)/gc) { $o .= $1 }
      elsif ($in =~ /\G(<<<|[<>]&|&>)/gc) { $o .= $1; $seg .= $1 }
      elsif ($in =~ /\G<<(-?)[ \t]*(?:\x27([^\x27\n]*)\x27|"([^"\n]*)"|(\\?)([\w.-]+))/gc) {
        my $quoted = defined $2 || defined $3 || $4;
        my $delim = defined $2 ? $2 : defined $3 ? $3 : $5;
        my $opener = substr($in, $-[0], $+[0] - $-[0]);
        push @pending, { dash => $1, delim => $delim, quoted => $quoted,
          before => $outer . $seg, at => length $o, len => length $opener };
        $o .= $opener;
        $seg .= $opener;
      }
      elsif ($in =~ /\G([;|&{}])/gc) { $o .= $1; $seg = "" }
      else {
        $in =~ /\G([^\n\\\x27"\$()<>#;|&{}]+|.)/sgc;
        $o .= $1;
        $seg .= $1;
      }
    }
    return $o;
  }

  pos($in) = 0;
  print code("", "");
' 2>/dev/null)" || scan="$joined"

# Drop comments and continuations, and blank quoted text that is data, not a
# command: the argument of a message-style flag (-m, --body, --title, ...) or
# anything quoted in an echo/printf/grep/rg. Other quoted strings stay, since
# they may be a real argument (`git push -f origin "main"`) or code
# (`bash -c "..."`, `ssh host "..."`).
data_cmd_re='^\s*(?:echo|printf|grep|rg|git(?:\s+-C\s+\S+)?\s+grep)\s'
data_flag_re='(?:^|\s)(?:-[a-zA-Z]*m|--(?:message|body|title|notes|subject|description|comment|reason|grep))(?:=|\s*)$'
# `-t`/`-b` carry text only for gh, and `-S`/`-G` are search patterns only for
# git's history commands; elsewhere their argument can be code (`env -S`).
gh_flag_re='(?:^|\s)-[tb](?:=|\s*)$'
gh_cmd_re='^\s*(?:\w+=\S*\s+)*gh\s'
pickaxe_flag_re='(?:^|\s)-[SG]\s*$'
pickaxe_cmd_re='^\s*git\s(?:.*\s)?(?:log|show|diff)\s'
shell_pipe_re="\\|&?\\s*(?:(?:sudo|env)\\s+)?(?:[^|\\s]*/)?${shells}(?=[\\s;&|)<>}]|\$)"
scan="$(printf '%s' "$scan" |
  CMD_RE="$data_cmd_re" FLAG_RE="$data_flag_re" GH_FLAG_RE="$gh_flag_re" GH_CMD_RE="$gh_cmd_re" \
    PICKAXE_FLAG_RE="$pickaxe_flag_re" PICKAXE_CMD_RE="$pickaxe_cmd_re" SHELLS="$shells" \
    perl -0777 -ne '
  my ($data_cmd, $data_flag) = (qr/$ENV{CMD_RE}/, qr/$ENV{FLAG_RE}/);
  my ($gh_flag, $gh_cmd) = (qr/$ENV{GH_FLAG_RE}/, qr/$ENV{GH_CMD_RE}/);
  my ($pick_flag, $pick_cmd) = (qr/$ENV{PICKAXE_FLAG_RE}/, qr/$ENV{PICKAXE_CMD_RE}/);
  my $to_shell = qr{\G&?\s*(?:(?:sudo|env)\s+)?(?:[^|\s]*/)?$ENV{SHELLS}(?=[\s;&|)<>\}]|$)};
  # $bound: a "#" here would start a comment.
  my ($o, $seg, $is_data_cmd, $bound) = ("", "", undef, 1);
  # Offset in $o and text of what was blanked in this pipeline.
  my @blanked;
  while (/\G(?:(\x27[^\x27]*\x27)|("(?:[^"\\]++|\\.)*+")|(\\.)|(.))/gcs) {
    my ($sq, $dq, $esc, $ch) = ($1, $2, $3, $4);
    if (defined $ch && $ch eq "#" && $bound) { /\G[^\n]*/gc; next }
    next if defined $esc && $esc eq "\\\n";
    my $c = defined $esc ? $esc : $ch;
    if (defined $sq || defined $dq) {
      # Decided once per segment: rescanning it at every quote is quadratic.
      $is_data_cmd = $seg =~ $data_cmd ? 1 : 0
        if !defined $is_data_cmd && $seg =~ /^\s*\S+\s/;
      my $tail = substr($seg, -64);
      my $data = $is_data_cmd || $tail =~ $data_flag
        || ($tail =~ $gh_flag && $seg =~ $gh_cmd)
        || ($tail =~ $pick_flag && $seg =~ $pick_cmd);
      $c = defined $sq ? $sq : $dq;
      $c =~ s/\\\n//g;
      if ($data && (defined $sq || $c !~ /\$\(|`/)) {
        push @blanked, [length $o, substr($c, 1, -1)];
        $c = "Q";
      }
    }
    $o .= $c;
    if (defined $ch && $ch =~ /[;&|\n(){}`]/) {
      ($seg, $is_data_cmd) = ("", undef);
      # Quoted data piped into a shell is code. Last first: offsets stay valid.
      if ($ch eq "|" && /$to_shell/gc) {
        substr($o, $_->[0], 1) = "\x22$_->[1]\x22" for reverse @blanked;
        @blanked = ();
        pos($_) = $-[0];
      }
      elsif ($ch eq ";" || $ch eq "\n") { @blanked = () }
    }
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

# repo_id DIR — which repository DIR is in, or "?".
repo_id() {
  git -C "$1" rev-parse --absolute-git-dir 2>/dev/null || echo '?'
}

# Branches that a `switch`/`checkout` earlier in the command may leave checked
# out in $switch_repo: "@" is what git reports now, "=" a detached HEAD and "?"
# unknown. $fallback holds those possible if a link in the `&&` chain failed.
switch_repo=''
possible='@'
fallback=''
maybe=0 # 1 after `||`: the next command may not run at all

end_chain() {
  possible="$possible $fallback"
  fallback=''
  maybe=$1
}

# Sets $branch to what may be checked out in $repo_dir, preferring a protected
# one ("" when detached).
read_branch() {
  local state states='@' id
  if [[ -n "$switch_repo" ]]; then
    id="$(repo_id "$repo_dir")"
    [[ "$id" != "$switch_repo" && "$id" != '?' && "$switch_repo" != '?' ]] || states="$possible"
  fi
  set -f
  for state in $states; do
    case "$state" in
    @) branch="$(git -C "$repo_dir" branch --show-current 2>/dev/null)" ||
      block "can't tell which branch is checked out for this forced push; name the branch explicitly" ;;
    '?') block "can't tell which branch is checked out for this forced push; name the branch explicitly" ;;
    =) branch='' ;;
    *) branch="$state" ;;
    esac
    is_protected "$branch" && break
  done
  set +f
  return 0
}

# track_switch CERTAIN SUBCOMMAND ARGS... — records one `switch`/`checkout`.
track_switch() {
  local certain="$1" sub="$2" tok target='' create='' want_create=0 detach=0 track=0 skip=0 positional=0 id
  shift 2
  for tok in "$@"; do
    if [[ $skip -eq 1 ]]; then
      skip=0
    elif [[ $want_create -eq 1 ]]; then
      create="$tok"
      want_create=0
    else
      case "$tok" in
      --)
        # Anything after `--` is a path, and checking out paths moves nothing.
        return 0
        ;;
      -p | --patch) return 0 ;;
      --create | --force-create | --orphan) want_create=1 ;;
      --create=* | --force-create=* | --orphan=*) create="${tok#*=}" ;;
      --det*) detach=1 ;;
      --tr*) track=1 ;;
      --*) ;;
      -[bBcC]?*) create="${tok:2}" ;;
      -*[bBcC]) want_create=1 ;;
      -d) detach=1 ;;
      -t) track=1 ;;
      -?*) ;; # other options; a lone `-` is the previous branch
      '>' | '>>' | '<' | [0-9]'>' | [0-9]'>>') skip=1 ;;
      *[\<\>]*) ;;
      *)
        positional=$((positional + 1))
        [[ $positional -gt 1 ]] || target="$tok"
        ;;
      esac
    fi
  done

  if [[ -n "$create" ]]; then
    target="$create"
  elif [[ $detach -eq 1 ]]; then
    target='='
  elif [[ $positional -eq 0 || ($positional -gt 1 && "$sub" == checkout) ]]; then
    return 0
  elif [[ $track -eq 1 ]]; then
    target="${target#*/}"
  fi
  case "$target" in
  HEAD | @) return 0 ;;
  - | *@\{-* | *\$*) target='?' ;;
  *"$sp"*) return 0 ;; # no branch name has a space
  esac
  # `checkout NAME` restores a path when NAME is no branch.
  if [[ "$sub" == checkout && -z "$create" && $detach -eq 0 ]] &&
    ! git -C "$repo_dir" show-ref --verify --quiet "refs/heads/$target"; then
    certain=0
  fi

  id="$(repo_id "$repo_dir")"
  if [[ -n "$switch_repo" && "$switch_repo" != "$id" ]]; then
    id='?'
    certain=0
  fi
  switch_repo="$id"
  if [[ $certain -eq 1 && $maybe -eq 0 ]]; then
    fallback="$fallback $possible"
    possible="$target"
  else
    possible="$possible $target"
  fi
  return 0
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
    --al | --all | --b*) all=1 ;; # --branches is its newer name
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
        [[ "$tok" == *\{*,*\}* || "$tok" == *\{*..*\}* ]] &&
          block "forced push with a brace expansion can overwrite protected branches"
        [[ "$tok" == : || "$tok" == +: ]] && block "forced matching refspec can overwrite protected branches"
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
#   - where an `&&` chain ends there is a \003; line, or \003? for `||`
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
    my $continued = 0; # after &&, || or | a newline does not end the command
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
      elsif ($$t =~ /\G\(/gc) { $flush->(";"); body($t, ")"); $prev = ""; $continued = 0 }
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
      elsif ($$t =~ /\G(\|\||&&|;;|\|&|[;|&\n)])/gc) {
        my $sep = $1;
        my $joins_lines = $sep eq "\n" && $continued && $seg !~ /\S/;
        $flush->($sep eq "|&" ? "|" : $sep =~ /^(?:\||&|\n)$/ ? $sep : ";");
        if (!$joins_lines && $sep ne ")") {
          $continued = $sep =~ /^(?:&&|\|\||\|&?)$/;
          push @out, $sep eq "||" ? "\x03?" : "\x03;" if $sep ne "&&";
        }
      }
      elsif ($$t =~ /\G([{}])/gc) {
        # Braces group only as words of their own: `HEAD@{0}` is one word.
        my $brace = $1;
        if (($seg eq "" || substr($seg, -1) =~ /\s/) && $$t =~ /\G(?=[\s;&|()<>]|$)/) { $flush->(";") }
        else { $seg .= $brace }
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
env_repo=0  # 1 once an exported GIT_DIR or GIT_WORK_TREE picks the repository
# A shell reading a pipe may run what an `echo` prints.
pipes_to_shell=0
matches "$scan" "$shell_pipe_re" && pipes_to_shell=1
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
  $'\003;')
    end_chain 0
    continue
    ;;
  $'\003?')
    end_chain 1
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
  if [[ $first -lt $n && $piped -eq 0 && $pipes_to_shell -eq 0 ]]; then
    case "${toks[$first]}" in
    echo | printf) continue ;; # its words are output, not a command
    esac
  fi
  if [[ $first -lt $n ]]; then
    case "${toks[$first]}" in
    export | GIT_DIR=* | GIT_WORK_TREE=*)
      # `export X=…`, or assignments alone, outlive their command.
      case "${toks[$((n - 1))]}" in
      GIT_DIR=* | GIT_WORK_TREE=*) env_repo=1 ;;
      esac
      ;;
    esac
  fi
  in_env=0
  other_repo=$env_repo
  # bash 3.2 arrays are lists: indexing walks from the start, so iterate with
  # `for` and only index or slice once `git` turns up. $i is the index of the
  # token after $tok.
  i=0
  for tok in "${toks[@]}"; do
    i=$((i + 1))
    case "$tok" in
    GIT_DIR=* | GIT_WORK_TREE=*) other_repo=1 ;;
    env | */env) in_env=1 ;;
    -C* | --chdir*) [[ $in_env -eq 0 ]] || other_repo=1 ;;
    esac
    # No command name is this long, and bash 3.2's ${x##*/} is quadratic, so
    # a huge token (a pasted blob) would blow the hook timeout.
    [[ ${#tok} -gt 256 ]] && continue
    # `\git` bypasses aliases; `/usr/bin/git` is still git.
    word="${tok#\\}"
    [[ "${word##*/}" == git ]] || continue
    # Skip git's own options (-C dir, -c k=v, --no-pager, ...) to find the subcommand.
    j=$i
    repo_dir="$cwd"
    [[ $other_repo -eq 0 ]] || repo_dir='?'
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
    if [[ $j -lt $n && ("${toks[$j]}" == switch || "${toks[$j]}" == checkout) ]]; then
      # Only a `git` in command position surely runs.
      certain=$((i - 1 == first))
      track_switch "$certain" "${toks[@]:$j}"
    fi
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
