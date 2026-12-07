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
