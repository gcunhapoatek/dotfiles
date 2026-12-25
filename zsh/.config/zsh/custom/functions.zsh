# fzfprev [fzf options] — file picker with a bat preview, file type header and
# checksum footer (files over 100 MB aren't hashed). ctrl-r narrows the list to
# git-tracked files (all files outside a repo).
#
# bat drops --style decorations when stdout isn't a TTY, as in fzf's preview,
# hence --decorations=always. focus starts with bg-cancel so moving on kills the
# previous file's still-running hashes instead of letting them pile up; the list
# label is a plain transform because bg-cancel would kill it too.
fzfprev() {
  fzf --style full \
    --border \
    --ghost 'Type in your query' \
    --border-label ' FZF PREVIEW ' --input-label ' Input ' --header-label ' File Type ' \
    --footer-label ' Hashes ' \
    --preview 'bat --color=always --decorations=always --style=numbers --line-range=:500 {}' \
    --bind 'result:transform-list-label:
        if [[ -z $FZF_QUERY ]]; then
          printf " %s items " $FZF_MATCH_COUNT
        else
          printf " %s matches for [%s] " $FZF_MATCH_COUNT "$FZF_QUERY"
        fi' \
    --bind 'focus:bg-cancel+transform-preview-label:[[ -n {} ]] && printf " Previewing [%s] " {}' \
    --bind 'focus:+bg-transform-header:[[ -n {} ]] && file --brief {}' \
    --bind 'focus:+bg-transform-footer:f={}
        if [[ ! -f $f ]]; then
          :
        elif [[ ! -r $f ]] || ! size=$(stat -Lf %z -- "$f" 2>/dev/null); then
          printf "Not hashed: unreadable\n"
        elif (( size > 100 * 1024 * 1024 )); then
          printf "Not hashed: larger than 100 MB\n"
        else
          printf "MD5:    %s\n" "$(md5sum < "$f" | cut -d" " -f1)"
          printf "SHA1:   %s\n" "$(sha1sum < "$f" | cut -d" " -f1)"
          printf "SHA256: %s\n" "$(sha256sum < "$f" | cut -d" " -f1)"
        fi' \
    --bind 'ctrl-r:change-list-label( Reloading the list )+reload(git ls-files 2>/dev/null || fd --type f --hidden --follow --exclude .git --strip-cwd-prefix)' \
    "$@"
}

# fe [query] — pick files with fzfprev (tab marks several) and open them all in
# $EDITOR. A single match opens without prompting; no match returns 1.
fe() {
  local -a files
  files=("${(@f)$(fzfprev --multi --select-1 --exit-0 --query="${1-}")}") || return
  # Word-split so an EDITOR with arguments (`code -w`) still works.
  ${=EDITOR:-nvim} "${files[@]}"
}

# rgf [query] — live ripgrep in fzf; enter opens the match in $EDITOR at its line.
# rg re-runs on every keystroke (fzf's own filtering is disabled). An empty
# query lists nothing rather than every line under the cwd. Fields are
# tab-separated, not rg's default ':', so paths containing ':' still split
# right; only a path containing a tab breaks.
rgf() {
  local rg_cmd='[[ -n {q} ]] && rg --column --line-number --no-heading --field-match-separator "\t" --color=always --smart-case --hidden --glob "!.git" -- {q} || true'
  # Empty stdin keeps fzf from running FZF_DEFAULT_COMMAND; start:reload
  # fills the list for the initial query instead. The preview runs on a pipe,
  # not a tty, so bat needs --decorations=always to keep its line numbers.
  : | fzf --ansi --disabled --query "$*" \
    --delimiter '\t' \
    --bind "start:reload:$rg_cmd" \
    --bind "change:reload:$rg_cmd" \
    --preview 'bat --color=always --decorations=always --style=numbers --highlight-line {2} {1}' \
    --preview-window '+{2}/2' \
    --bind 'ctrl-/:change-preview-window(down|hidden|)' \
    --bind 'enter:become(${=EDITOR:-nvim} +{2} {1})'
}

# fbr [query] — fuzzy-pick a local or remote branch, most recent first, and
# switch to it.
fbr() {
  git rev-parse --git-dir >/dev/null 2>&1 || { print -u2 'fbr: not a git repository'; return 1; }
  local ref
  # Lines are "label<TAB>ref". Local branches show their bare name; a branch
  # with no local copy shows once per remote ("origin/x", "upstream/x"), so
  # picking one is unambiguous even when several remotes carry it. Remote
  # copies of a branch that exists locally are hidden.
  ref=$(git for-each-ref --sort=-committerdate --format='%(refname)' refs/heads refs/remotes |
    awk '
      /^refs\/remotes\/[^\/]+\/HEAD$/ { next }
      { refs[++n] = $0 }
      /^refs\/heads\// { has_local[substr($0, 12)] = 1 }
      END {
        for (i = 1; i <= n; i++) {
          r = refs[i]
          if (r ~ /^refs\/heads\//) { print substr(r, 12) "\t" r; continue }
          label = substr(r, 14)
          name = label
          sub(/^[^\/]+\//, "", name)
          if (!(name in has_local)) print label "\t" r
        }
      }' |
    fzf --query="${1-}" --delimiter='\t' --with-nth=1 --accept-nth=2 \
      --preview 'git log --oneline --graph --color=always {2} --') || return
  if [[ $ref == refs/heads/* ]]; then
    git switch "${ref#refs/heads/}"
  else
    git switch --track "${ref#refs/remotes/}"
  fi
}

# fshow [git log args] — fuzzy git log browser with a delta preview. enter
# opens the commit in the pager, ctrl-y copies its hash.
fshow() {
  git rev-parse --git-dir >/dev/null 2>&1 || { print -u2 'fshow: not a git repository'; return 1; }
  # Only commit lines count: graph chars, the commit marker (* or o/</> with
  # --boundary/--left-right), then the hash. Text lines from --stat or -p and
  # graph-only lines leave h empty. Seven hex classes are spelled out because
  # fzf may read a {7,} quantifier as a field placeholder.
  local x='[0-9a-f]'
  local hash="h=\$(printf %s {} | grep -oE '^[|/\\_ .-]*[*o<>] +$x$x$x$x$x$x$x+' | grep -oE '$x+\$')"
  # reverse layout so the graph reads top-down, as in `git log`. enter forces
  # --paging=always: delta's default quits less on one-screen commits, which
  # would bounce straight back to fzf.
  git log --graph --color=always --format='%C(auto)%h%d %s %C(dim)(%cr) <%an>' "$@" |
    fzf --ansi --no-sort --layout=reverse \
      --header 'enter: show commit · ctrl-y: copy hash' \
      --preview "$hash"'; [[ -n $h ]] && git show --color=always "$h" | delta --width=$FZF_PREVIEW_COLUMNS' \
      --bind "ctrl-y:execute-silent:$hash"'; [[ -n $h ]] && printf %s "$h" | pbcopy' \
      --bind "enter:execute:$hash"'; [[ -n $h ]] && git show --color=always "$h" | delta --paging=always'
}

# fstash — browse stashes with a delta preview. enter applies the focused
# stash, ctrl-x drops it after a y/N prompt (git prints the dropped hash).
fstash() {
  git rev-parse --git-dir >/dev/null 2>&1 || { print -u2 'fstash: not a git repository'; return 1; }
  if [[ -z $(git stash list) ]]; then
    print -u2 'fstash: no stashes'
    return 1
  fi
  local ref
  ref=$(git stash list |
    fzf --delimiter=: --accept-nth=1 \
      --header 'enter: apply · ctrl-x: drop (asks first)' \
      --preview 'git stash show -p --color=always {1} | delta --width=$FZF_PREVIEW_COLUMNS' \
      --bind 'ctrl-x:execute(printf "Drop %s? [y/N] " {1}; read -r ans; [ "$ans" = y ] && git stash drop {1})+reload(git stash list)') || return
  git stash apply "$ref"
}

# fkill [signal] — fuzzy-pick your processes (tab to multi-select) and send them
# a signal (default TERM). ctrl-r reloads the list.
fkill() {
  local sig=${${1:-TERM}#-}
  # `kill -l` maps names to numbers and back, but echoes an unknown number as is.
  if [[ -z $sig || $(kill -l "$sig" 2>/dev/null) == (|$sig) ]]; then
    print -u2 "fkill: unknown signal: $1"
    return 2
  fi

  # -x: without it BSD ps drops processes that have no controlling terminal.
  local -a ps_cmd=(ps -x -U "$UID" -r -o pid,%cpu,%mem,start,command)
  local -a picked
  picked=("${(@f)$("${ps_cmd[@]}" | fzf --multi --header-lines=1 \
    --header 'tab: select · ctrl-r: reload' \
    --bind "ctrl-r:reload(${ps_cmd[*]})")}") || return

  local line rc=0
  for line in $picked; do
    if kill "-$sig" "${line[(w)1]}"; then
      print -r -- "fkill: sent $sig to ${line[(w)1,-1]}"
    else
      rc=1
    fi
  done
  return $rc
}

# killport <port> [signal] — send a signal (default TERM) to every process
# listening on TCP <port>, after printing the lsof table of what gets hit.
# Unprivileged lsof cannot see other users' processes, so root-owned listeners
# only show up (and die) under sudo.
killport() {
  local port=$1 sig=${${2:-TERM}#-}
  if [[ $port != <1-65535> ]]; then
    print -u2 "killport: usage: killport <port 1-65535> [signal]"
    return 2
  fi
  if [[ -z $sig || $(kill -l "$sig" 2>/dev/null) == (|$sig) ]]; then
    print -u2 "killport: unknown signal: $2"
    return 2
  fi

  local table
  table=$(lsof -nP -iTCP:"$port" -sTCP:LISTEN)
  if [[ -z $table ]]; then
    print -u2 "killport: nothing of yours listens on TCP port $port (root-owned? sudo lsof -nP -iTCP:$port -sTCP:LISTEN)"
    return 1
  fi
  print -r -- "$table"

  # -U: a listener bound to both IPv4 and IPv6 appears on two rows.
  local -aU pids
  local line
  for line in ${${(f)table}[2,-1]}; do
    pids+=(${line[(w)2]})
  done

  local pid
  local -a sent failed
  for pid in $pids; do
    if kill "-$sig" "$pid"; then sent+=($pid); else failed+=($pid); fi
  done
  (( $#sent )) && print -r -- "killport: sent $sig to $sent"
  if (( $#failed )); then
    print -u2 "killport: kill failed for $failed; for another user's process try: sudo kill -$sig $failed"
    return 1
  fi
}

# extract <archive>... — unpack each archive into the current directory, picking
# the tool by extension. Single-file .gz/.bz2/.xz/.zst keep the original. An
# archive with any entry that already exists here is skipped whole: bsdtar's
# -k alone would skip those entries silently and still exit 0.
# bsdtar reads tar (any compression), zip, 7z and rar natively, but its zstd
# support shells out to `zstd`, which macOS doesn't ship. .xz goes through
# compression_tool because macOS ships no xz binary.
extract() {
  if (( $# == 0 )); then
    print -u2 "usage: extract <archive>..."
    return 2
  fi

  local f out e rc=0
  local -a entries clashes
  for f in "$@"; do
    if [[ ! -f $f ]]; then
      print -u2 "extract: no such file: $f"
      rc=1
      continue
    fi

    case ${(L)f} in
      *.tar.zst|*.zst)
        if (( ! $+commands[zstd] )); then
          print -u2 "extract: $f needs zstd (brew install zstd)"
          rc=1
          continue
        fi
        ;|
      *.tar|*.tar.gz|*.tgz|*.tar.bz2|*.tbz2|*.tar.xz|*.txz|*.tar.zst|*.zip|*.7z|*.rar)
        entries=("${(@f)$(tar -tf "$f")}") || { rc=1; continue; }
        clashes=()
        for e in $entries; do
          [[ ( -e $e || -L $e ) && ! -d $e ]] && clashes+=($e)
        done
        if (( $#clashes )); then
          print -u2 "extract: skipping $f, it would overwrite: ${(j:, :)clashes}"
          rc=1
          continue
        fi
        tar -xkf "$f" || rc=1
        ;;
      *.gz|*.bz2|*.xz|*.zst)
        out=${f:t:r}
        if [[ -e $out ]]; then
          print -u2 "extract: $out already exists, skipping $f"
          rc=1
          continue
        fi
        case ${(L)f} in
          *.gz)  gzip -dc -- "$f" > "$out" ;;
          *.bz2) bzip2 -dc -- "$f" > "$out" ;;
          *.xz)  compression_tool -decode -a lzma -i "$f" -o "$out" ;;
          *.zst) zstd -dcq -- "$f" > "$out" ;;
        esac || { rm -f -- "$out"; rc=1; }
        ;;
      *)
        print -u2 "extract: unknown archive type: $f"
        rc=1
        ;;
    esac
  done
  return $rc
}

# fbrew [-u] — fuzzy-pick formulae/casks and install them; -u picks from
# installed leaves and casks and uninstalls instead.
fbrew() {
  local action=install
  case $1 in
    '') ;;
    -u) action=uninstall ;;
    *)
      print -u2 "usage: fbrew [-u]"
      return 2
      ;;
  esac

  # Each line is "<kind> <name>": a formula and a cask can share a name
  # (e.g. docker), so the kind decides --formula vs --cask.
  local picked
  picked=$(
    if [[ $action == install ]]; then
      brew formulae | sed 's/^/formula /'
      brew casks | sed 's/^/cask /'
    else
      brew leaves | sed 's/^/formula /'
      brew list --cask | sed 's/^/cask /'
    fi | fzf --multi --prompt "brew $action> " \
      --preview 'brew info --{1} {2}'
  ) || return

  local kind name
  local -a formulae casks
  while read -r kind name; do
    if [[ $kind == cask ]]; then casks+=($name); else formulae+=($name); fi
  done <<< $picked

  local rc=0
  (( $#formulae )) && { brew $action --formula $formulae || rc=1; }
  (( $#casks )) && { brew $action --cask $casks || rc=1; }

  if [[ $action == install ]]; then
    print "fbrew: the Brewfile is this machine's source of truth — add the entries there."
  fi
  return $rc
}

# wifipass [ssid] — password for the current (or named) network. Wi-Fi keys live
# in the root-only System keychain; networks joined without admin rights land in
# the login keychain instead, whose read triggers a GUI auth prompt. -D limits
# the lookup to Wi-Fi items, so another item whose account equals the SSID
# can't answer.
# SSID lookup mirrors sketchybar's plugins/wifi.sh: `networksetup
# -getairportnetwork` broke in macOS 14.4, and since 15.6 `ipconfig getsummary`
# prints <redacted> unless the terminal has Location Services permission.
wifipass() {
  local ssid=$1
  local kind='AirPort network password'

  if [[ -z $ssid ]]; then
    local iface=$(networksetup -listallhardwareports 2>/dev/null |
      awk '/Hardware Port: Wi-Fi/{getline; print $2; exit}')
    ssid=$(ipconfig getsummary "${iface:-en0}" 2>/dev/null | awk -F' SSID : ' '/ SSID : / {print $2; exit}')
  fi

  if [[ -z $ssid || $ssid == '<redacted>' ]]; then
    print -u2 "wifipass: macOS hides the current SSID without Location Services permission — pass it explicitly: wifipass <ssid>"
    return 1
  fi

  sudo security find-generic-password -D "$kind" -wa "$ssid" /Library/Keychains/System.keychain 2>/dev/null \
    || security find-generic-password -D "$kind" -wa "$ssid"
}

# y [yazi args] — yazi wrapper that cds the shell to where you left off.
# q quits and changes directory; Q quits without changing it.
y() {
  local tmp cwd
  tmp=$(mktemp -t "yazi-cwd.XXXXXX")
  command yazi "$@" --cwd-file="$tmp"
  IFS= read -r -d '' cwd < "$tmp"
  [[ -n $cwd && $cwd != "$PWD" && -d $cwd ]] && builtin cd -- "$cwd"
  command rm -f -- "$tmp"
}

# wmreset — restart AeroSpace, JankyBorders and SketchyBar, for when windows stop
# tiling (usually after an AeroSpace update). Kills by process name because the
# `aerospace` CLI can't reach a hung or version-mismatched server. AeroSpace's
# after-startup-command brings back borders and the event bridge; SketchyBar
# restarts last so its first paint finds AeroSpace up.
wmreset() {
  local i
  killall AeroSpace borders 2>/dev/null
  for i in {1..50}; do
    pgrep -xq AeroSpace || break
    sleep 0.1
  done
  if pgrep -xq AeroSpace; then
    killall -9 AeroSpace
    sleep 0.5
  fi

  open -a AeroSpace || return
  for i in {1..50}; do
    aerospace list-workspaces --focused &>/dev/null && break
    sleep 0.1
  done
  brew services restart sketchybar || return

  if ! aerospace list-workspaces --focused &>/dev/null; then
    print -u2 'wmreset: AeroSpace is not responding; check System Settings > Privacy & Security > Accessibility'
    return 1
  fi
}
