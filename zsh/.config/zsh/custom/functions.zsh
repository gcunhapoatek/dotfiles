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
    --preview 'bat --color=always --decorations=always --style=numbers --line-range=:500 -- {}' \
    --bind 'result:transform-list-label:
        if [[ -z $FZF_QUERY ]]; then
          printf " %s items " $FZF_MATCH_COUNT
        else
          printf " %s matches for [%s] " $FZF_MATCH_COUNT "$FZF_QUERY"
        fi' \
    --bind 'focus:bg-cancel+transform-preview-label:[[ -n {} ]] && printf " Previewing [%s] " {}' \
    --bind 'focus:+bg-transform-header:[[ -n {} ]] && file --brief -- {}' \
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
    --bind 'ctrl-r:change-list-label( Reloading the list )+reload(git -c core.quotePath=false ls-files 2>/dev/null || fd --type f --hidden --follow --exclude .git --strip-cwd-prefix)' \
    "$@"
}

# fe [query] — pick files with fzfprev (tab marks several) and open them all in
# $EDITOR. A single match opens without prompting; no match returns 1.
fe() {
  local -a files
  files=("${(@f)$(fzfprev --multi --select-1 --exit-0 --query="${1-}")}") || return
  # Word-split so an EDITOR with arguments (`code -w`) still works. --: nvim
  # would run a file named `+cmd` as an Ex command.
  ${=EDITOR:-nvim} -- "${files[@]}"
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
    --preview 'bat --color=always --decorations=always --style=numbers --highlight-line {2} -- {1}' \
    --preview-window '+{2}/2' \
    --bind 'ctrl-/:change-preview-window(down|hidden|)' \
    --bind 'enter:become(${=EDITOR:-nvim} +{2} -- {1})'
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
# archive with any entry that already exists here is skipped whole. It is
# unpacked aside first: bsdtar's -k alone skips such entries silently and still
# exits 0, and `tar -t` prints escaped names that don't match the files.
# bsdtar reads tar (any compression), zip, 7z and rar natively, but its zstd
# support shells out to `zstd`, which macOS doesn't ship. .xz goes through
# compression_tool because macOS ships no xz binary.
extract() {
  if (( $# == 0 )); then
    print -u2 "usage: extract <archive>..."
    return 2
  fi

  local f out tmp entry name rc=0
  local -a clashes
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
        tmp=$(mktemp -d "$PWD/.extract.XXXXXX") || { rc=1; continue; }
        {
          if ! tar -xf "$f" -C "$tmp"; then
            rc=1
            continue
          fi
          clashes=()
          for entry in $tmp/**/*(ND); do
            name=${entry#$tmp/}
            # Only real directories may merge.
            [[ ( -e $name || -L $name ) && ! ( -d $entry && ! -L $entry && -d $name && ! -L $name ) ]] &&
              clashes+=($name)
          done
          if (( $#clashes )); then
            print -ru2 -- "extract: skipping $f, it would overwrite: ${(j:, :)clashes}"
            rc=1
            continue
          fi
          extract-move "$tmp" || rc=1
        } always {
          # An archive can hold read-only directories.
          chmod -R u+w "$tmp"
          command rm -rf -- "$tmp"
        }
        ;;
      *.gz|*.bz2|*.xz|*.zst)
        out=${f:t:r}
        if [[ -e $out || -L $out ]]; then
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

# extract-move <dir> [prefix] — move what <dir> holds to ./<prefix>, merging
# into directories that exist. extract has already ruled out clashes.
extract-move() {
  local entry name rc=0
  for entry in $1/*(ND); do
    name=$2${entry:t}
    if [[ -d $name ]]; then
      extract-move $entry $name/ || rc=1
    elif [[ -d $entry && ! -L $entry && ! -w $entry ]]; then
      # macOS can't rename a read-only directory into another one.
      chmod u+w $entry && command mv -n -- $entry $name && chmod u-w $name || rc=1
    else
      command mv -n -- $entry $name || rc=1
    fi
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

# diskclean-targets <category> — set $reply to what the category occupies on
# disk; all but brew, npm, pnpm, uv, pip and Go are cleaned by deleting exactly
# these. Playwright is limited to browser builds because the MCP profiles (and
# their logins) sit in the same directory.
diskclean-targets() {
  local caches=~/Library/Caches
  reply=()
  case $1 in
    brew)       (( $+commands[brew] )) && reply=("$(brew --cache 2>/dev/null)") ;;
    npm)        (( $+commands[npm] )) && reply=("$(command npm config get cache 2>/dev/null)/_cacache") ;;
    pnpm)       (( $+commands[pnpm] )) && reply=("$(pnpm store path 2>/dev/null)") ;;
    uv)         (( $+commands[uv] )) && reply=("$(uv cache dir 2>/dev/null)") ;;
    pip)        (( $+commands[pip3] )) && reply=("$(pip3 cache dir 2>/dev/null)") ;;
    gobuild)    (( $+commands[go] )) && reply=("$(go env GOCACHE 2>/dev/null)") ;;
    gomod)      (( $+commands[go] )) && reply=("$(go env GOMODCACHE 2>/dev/null)") ;;
    nvm)        [[ -n $NVM_DIR ]] && reply=($NVM_DIR/.cache/*(ND)) ;;
    sdkman)     [[ -n $SDKMAN_DIR ]] && reply=($SDKMAN_DIR/tmp/*(ND)) ;;
    logs)       reply=(~/Library/Logs/**/*(ND.m+7)) ;;
    playwright) reply=($caches/ms-playwright/{chromium,chromium_headless_shell,firefox,webkit,ffmpeg}-<->(N/)) ;;
    brave)      reply=($caches/BraveSoftware/*(ND)) ;;
    firefox)    reply=($caches/Firefox/*(ND)) ;;
    spotify)    reply=($caches/com.spotify.client/*(ND)) ;;
    trash)      reply=(~/.Trash) ;;
  esac
}

# diskclean-clean <category>
diskclean-clean() {
  local -a reply
  case $1 in
    # cleanup also autoremoves, which would uninstall formulae nobody picked.
    brew)    HOMEBREW_NO_AUTOREMOVE=1 brew cleanup -s --prune=all ;;
    npm)     command npm cache clean --force ;;
    pnpm)    pnpm store prune ;;
    uv)      uv cache clean ;;
    pip)     pip3 cache purge ;;
    gobuild) go clean -cache ;;
    gomod)   go clean -modcache ;;
    # -f: the review step already asked, and docker's own prompt would be hidden.
    docker)  docker system prune -f ;;
    # Finder can empty the Trash without the terminal having Full Disk Access.
    trash)   osascript -e 'tell application "Finder" to empty trash' ;;
    *)
      diskclean-targets "$1"
      # xargs: one rm with thousands of paths exceeds the argument limit.
      (( ! $#reply )) || print -rN -- $reply | xargs -0 rm -rf --
      ;;
  esac
}

# diskclean-human <KiB>
diskclean-human() {
  awk -v k="$1" 'BEGIN {
    if (k >= 1048576) printf "%.1fG", k / 1048576
    else if (k >= 1024) printf "%.0fM", k / 1024
    else printf "%dK", k
  }'
}

# diskclean-measure <category> — set $REPLY to its size in KiB and $reply to its
# du lines ("<KiB>\t<path>"), largest first. Status 1: nothing to offer.
diskclean-measure() {
  local key=$1 item kib=0
  local -a items usage
  if [[ $key == docker ]]; then
    reply=()
    (( $+commands[docker] )) && docker info &>/dev/null || return 1
  else
    diskclean-targets $key
    reply=(${^reply}(N))
    (( $#reply )) || return 1
    # A single directory is broken down into its entries for the preview.
    items=($reply)
    [[ $#reply -eq 1 && -d $reply[1] ]] && items=($reply[1]/*(ND))
    # macOS privacy protection blocks listing the Trash without Full Disk Access.
    if [[ $key != trash ]] || command ls -A ~/.Trash &>/dev/null; then
      (( $#items )) || return 1
      # xargs for the same argument limit as in diskclean-clean.
      usage=(${(f)"$(print -rN -- $items | xargs -0 du -sk -- 2>/dev/null | sort -rn)"})
      for item in $usage; do (( kib += ${item%%$'\t'*} )); done
      (( kib )) || return 1
    fi
  fi
  REPLY=$kib
  reply=($usage)
}

# diskclean-preview <category> <name> <tier> <note> [du line…] — print the
# preview text. Reads the caller's tier_color, bold, dim and off.
diskclean-preview() {
  local key=$1 name=$2 tier=$3 note=$4 item folder
  local -a usage=("${@:5}")

  print -r -- "$bold$name$off  "$'\e['"$tier_color[$tier]m$tier$off"
  print -r -- "$note"
  if (( $#usage )); then
    print -r -- $'\n'"${dim}Largest items$off"
    for item in ${usage[1,10]}; do
      printf '%7s  %s\n' "$(diskclean-human ${item%%$'\t'*})" "${${item#*$'\t'}:t}"
    done
    # Old logs come from many folders, so name their common root.
    folder=${usage[1]#*$'\t'}
    folder=${(D)folder:h}
    [[ $key == logs ]] && folder='~/Library/Logs'
    print -r -- $'\n'"$dim$folder$off"
  elif [[ $key == trash ]]; then
    print -r -- $'\n'"Size hidden: the terminal lacks Full Disk Access."
  fi
}

# diskclean-bar <value> <max> — set $REPLY to a ten-cell bar, rounded up.
diskclean-bar() {
  local filled
  (( filled = $1 ? ($1 * 10 + $2 - 1) / $2 : 0 ))
  REPLY="${(l:filled::█:)}${(l:10-filled::·:)}"
}

# diskclean-frame top <title> | line <text> | bottom — print one piece of the
# box around every screen but the picker, piece by piece so it can grow while
# cleaning. Below 56 columns a row doesn't fit inside, so the borders go. Reads
# the caller's width, edge and off.
diskclean-frame() {
  local boxed=$(( width >= 56 )) plain pad
  case $1 in
    top)
      if (( boxed )); then
        (( pad = width - ${(m)#2} - 5 ))
        print -r -- "$edge╭─ $off$2$edge ${(l:pad::─:)}╮$off"
      else
        print -r -- "$2"
      fi
      ;;
    line)
      if (( boxed )); then
        plain=${2//$'\e['<->m/}
        (( pad = width - 6 - ${(m)#plain} ))
        (( pad > 0 )) || pad=0
        print -r -- "$edge│$off  $2${(l:pad:)}  $edge│$off"
      else
        print -r -- "  $2"
      fi
      ;;
    bottom)
      (( ! boxed )) || print -r -- "$edge╰${(l:width-2::─:)}╯$off"
      ;;
  esac
}

# diskclean-wrap <indent> <text> — print the text as frame lines, wrapped to
# fit. Reads what diskclean-frame reads.
diskclean-wrap() {
  local indent=$1 line room
  (( room = width - 6 - indent ))
  for line in ${(f)"$(print -r -- "$2" | fold -s -w $room)"}; do
    diskclean-frame line "${(l:indent:)}${line% }"
  done
}

# diskclean-spin <name> — redraw the current row until killed. Reads what
# diskclean-frame reads.
diskclean-spin() {
  local -a ticks=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  local i=0
  while true; do
    print -rn -- $'\r'"$(diskclean-frame line "${ticks[i % $#ticks + 1]}  $1")"
    (( i += 1 ))
    sleep 0.1
  done
}

# diskclean-unspin — stop the caller's spinner, if any, and erase its row.
diskclean-unspin() {
  [[ -n $spinner ]] || return 0
  kill $spinner 2>/dev/null
  wait $spinner 2>/dev/null
  spinner=''
  print -n -- $'\r\e[K\e[?25h'
}

# diskclean-rows — build the picker rows, "<category>\t<KiB>\t<text>", safe
# first and largest first in a tier. Reads the caller's found, names, tiers,
# sizes, tier_color, dim and off; sets its rows and marks (the fzf actions that
# mark the safe rows).
diskclean-rows() {
  local key tier item kib size max=1 REPLY
  rows=() marks=''
  for key in $found; do (( sizes[$key] > max )) && max=$sizes[$key]; done
  for tier in safe optional permanent; do
    for item in ${(f)"$(for key in $found; do
      [[ $tiers[$key] == $tier ]] && print -r -- "$sizes[$key] $key"
    done | sort -rn)"}; do
      key=${item#* } kib=$sizes[$key]
      size='?'
      (( kib )) && size=$(diskclean-human $kib)
      diskclean-bar $kib $max
      rows+=("$key"$'\t'"$kib"$'\t'"${(l:6:)size}  $dim$REPLY$off  ${(r:21:)names[$key]}"$'\e['"$tier_color[$tier]m$tier$off")
      [[ $tier == safe ]] && marks+="pos($#rows)+toggle+"
    done
  done
}

# diskclean-pick — let the user mark rows in fzf and print the chosen
# categories; the status is fzf's. Reads the caller's rows, marks and tmp (the
# folder of previews).
diskclean-pick() {
  local total='if [ "$FZF_SELECT_COUNT" -eq 0 ]; then
      echo " Nothing marked. Press space to mark a row."
    else
      printf "%s\n" {+2} | awk -v n="$FZF_SELECT_COUNT" "
        { kib += \$1; if (\$1 == 0) unknown = 1 }
        END {
          printf \" %d marked, up to %.1f GB\", n, kib / 1048576
          if (unknown) printf \" plus unknown sizes\"
        }"
    fi'
  # A fixed height: with ~ (fit to content) the boxes squeeze the list down to
  # a row. 9 = the borders of the three boxes, header, footer and a spare line.
  # In a narrow window the details go below and need their own lines.
  local height=$(( $#rows + 9 )) details='right,44%,wrap' room
  if (( COLUMNS < 100 )); then
    room=$(( LINES - height - 1 ))
    if (( room >= 5 )); then
      (( room = room > 10 ? 10 : room, height += room ))
      details="down,$room,wrap"
    else
      details=hidden
    fi
  fi

  # Enter does nothing with no marks: fzf would otherwise take the focused row.
  print -rl -- $rows |
    fzf --ansi --multi --sync --no-input --layout=reverse --height="$height" \
      --delimiter='\t' --with-nth=3 --accept-nth=1 --with-shell='sh -c' \
      --style=full:rounded --marker='✓ ' --pointer='▌' --info=hidden \
      --list-label=' Disk cleanup ' --footer=' ' \
      --header='space mark  n none  s safe  ? details  enter review  esc quit' \
      --preview="cat '$tmp'/{1}" --preview-window="$details" --bind='?:toggle-preview' \
      --bind="start:${marks}pos(1)+transform-footer:$total" \
      --bind="multi:transform-footer:$total" \
      --bind='space:toggle,tab:toggle,j:down,k:up,q:abort' \
      --bind='double-click:ignore' \
      --bind="n:deselect-all,s:deselect-all+${marks}pos(1)" \
      --bind='enter:transform:[ "$FZF_SELECT_COUNT" -gt 0 ] && echo accept || echo bell'
}

# diskclean-confirm <category…> — show the rows that will be deleted and ask.
# Reads the caller's rows, sizes and trash_warning, and what diskclean-frame
# reads. Status 1: declined.
diskclean-confirm() {
  local key row size='?' label=total total_kib=0 REPLY

  diskclean-frame top 'Ready to delete'
  for key; do
    (( sizes[$key] )) || label='total, plus unknown sizes'
    (( total_kib += sizes[$key] ))
    row=${(M)rows:#$key$'\t'*}
    diskclean-frame line "${row##*$'\t'}"
    # Repeated here because a small window hides the preview.
    [[ $key == trash ]] && diskclean-wrap 8 "$trash_warning"
  done
  (( total_kib )) && size=$(diskclean-human $total_kib)
  diskclean-frame line ''
  diskclean-frame line "${(l:6:)size}  $label"
  diskclean-frame bottom
  if ! read -q "?  Delete these permanently? [y/N] "; then
    print -r -- $'\n'"Nothing was deleted."
    return 1
  fi
  print
}

# diskclean-run <category…> — clean each one behind a spinner and report the
# free space. A tool's output shows only if it fails. Reads the caller's names
# and tmp, and what diskclean-frame reads. Status 1: something failed.
diskclean-run() {
  # no_monitor: no job messages for the spinner.
  setopt local_options no_monitor
  local key output spinner='' rc=0 log=$tmp/log
  local before=$(command df -h ~ | awk 'NR == 2 { print $4 }')

  diskclean-frame top Cleaning
  {
    for key; do
      if [[ -t 1 ]]; then
        print -n -- $'\e[?25l'
        diskclean-spin $names[$key] &
        spinner=$!
      fi
      # The cleaner stays in the foreground so ctrl-c reaches it, and gets no
      # stdin: a prompt nobody can see would hang it.
      if diskclean-clean $key </dev/null &>|$log; then
        diskclean-unspin
        diskclean-frame line $'\e[32m✓'"$off  $names[$key]"
      else
        diskclean-unspin
        diskclean-frame line $'\e[31m✗'"$off  $names[$key]  failed"
        # Colours, progress redraws and tabs would break the frame's padding.
        output=$(expand < $log |
          LC_ALL=C sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g; s/\r*$//; s/.*\r//; s/[[:cntrl:]]//g; /^ *$/d' |
          tail -n 5)
        diskclean-wrap 3 "$output"
        rc=1
      fi
    done
    diskclean-frame line ''
    diskclean-frame line "Free space: $before before, $(command df -h ~ | awk 'NR == 2 { print $4 }') now"
  } always {
    diskclean-unspin
    diskclean-frame bottom
  }
  return $rc
}

# diskclean [-n] — like Windows Disk Cleanup: size up caches, logs and the
# Trash, pick categories in fzf ("safe" ones start marked), confirm, clean.
# -n only prints the sizes. "?" means the size can't be read.
diskclean() {
  if [[ $# -gt 1 || ( $# -eq 1 && $1 != -n ) ]]; then
    print -u2 "usage: diskclean [-n]"
    return 2
  fi

  local trash_warning='Cannot be recovered. Also empties the Trash of iCloud Drive and other disks, not counted in the size.'
  # <category> <tier> <name> <what cleaning it costs you>
  local -a categories=(
    brew       safe      'Homebrew'            'Old versions and downloads. Fetched again when needed.'
    npm        safe      'npm cache'           'Packages download again on the next install.'
    pnpm       safe      'pnpm store'          'Only packages no project uses, so you get back less than shown.'
    uv         safe      'uv cache'            'Packages download again on the next install.'
    pip        safe      'pip cache'           'Packages download again on the next install.'
    gobuild    safe      'Go build cache'      'The next build is slower.'
    nvm        safe      'nvm downloads'       'Installed Node versions stay.'
    sdkman     safe      'SDKMAN temp files'   'Leftovers from installs.'
    logs       safe      'Old logs'            'Files in ~/Library/Logs older than 7 days.'
    gomod      optional  'Go modules'          'Every module downloads again.'
    playwright optional  'Playwright browsers' 'Run playwright install before the next test. Profiles stay.'
    brave      optional  'Brave cache'         'Quit Brave first. Pages load slower once.'
    firefox    optional  'Firefox cache'       'Quit Firefox first. Pages load slower once.'
    spotify    optional  'Spotify cache'       'Quit Spotify first. Music streams again.'
    docker     permanent 'Docker leftovers'    'Stopped containers, unused networks, dangling images, build cache.'
    trash      permanent 'Trash'               "$trash_warning"
  )
  local -A tier_color=(safe 32 optional 33 permanent 31)
  local bold=$'\e[1m' dim=$'\e[2m' off=$'\e[0m'
  # The frame's border is the colour of fzf's.
  local edge=$'\e[38;2;108;112;134m'
  local width=$(( COLUMNS > 0 && COLUMNS < 72 ? COLUMNS : 72 ))

  local tmp
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/diskclean.XXXXXX") || return
  {
    local key tier name note picked marks line measured=0 REPLY
    local -a reply found rows
    local -A names tiers sizes

    for key tier name note in $categories; do
      if [[ -t 2 ]]; then
        diskclean-bar $measured $(( $#categories / 4 ))
        print -nu2 -- $'\r\e[K'"  $dim$REPLY$off  Measuring $name"
      fi
      (( measured += 1 ))
      diskclean-measure $key || continue
      found+=($key)
      names[$key]=$name tiers[$key]=$tier sizes[$key]=$REPLY
      diskclean-preview $key $name $tier $note $reply > $tmp/$key
    done
    [[ -t 2 ]] && print -nu2 -- $'\r\e[K'

    if (( ! $#found )); then
      if [[ -t 1 ]]; then
        diskclean-frame top 'Disk cleanup'
        diskclean-frame line 'Nothing to clean'
        diskclean-frame bottom
      else
        print 'diskclean: nothing to clean'
      fi
      return 0
    fi

    diskclean-rows
    if [[ $1 == -n ]]; then
      local -a lines=(${rows##*$'\t'})
      if [[ -t 1 ]]; then
        diskclean-frame top 'Disk cleanup'
        for line in $lines; do diskclean-frame line "$line"; done
        diskclean-frame bottom
      else
        print -rl -- ${lines//$'\e['<->m/}
      fi
      return 0
    fi

    picked=$(diskclean-pick) || return
    diskclean-confirm ${(f)picked} || return
    diskclean-run ${(f)picked}
  } always {
    command rm -rf -- "$tmp"
  }
}
