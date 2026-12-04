# fzfprev [fzf options] — file picker with a bat preview, file type header and
# checksum footer. ctrl-r narrows the list to git-tracked files (all files
# outside a repo).
fzfprev() {
  fzf --style full \
    --border \
    --ghost 'Type in your query' \
    --border-label ' FZF PREVIEW ' --input-label ' Input ' --header-label ' File Type ' \
    --footer-label ' Hashes ' \
    --preview 'bat --color=always --style=numbers --line-range=:500 {}' \
    --bind 'result:bg-transform-list-label:
        if [[ -z $FZF_QUERY ]]; then
          echo " $FZF_MATCH_COUNT items "
        else
          echo " $FZF_MATCH_COUNT matches for [$FZF_QUERY] "
        fi' \
    --bind 'focus:bg-transform-preview-label:[[ -n {} ]] && printf " Previewing [%s] " {}' \
    --bind 'focus:+bg-transform-header:[[ -n {} ]] && file --brief {}' \
    --bind 'focus:+bg-transform-footer:if [[ -n {} ]]; then
          echo "MD5:    $(md5sum < {})"
          echo "SHA1:   $(sha1sum < {})"
          echo "SHA256: $(sha256sum < {})"
        fi' \
    --bind 'ctrl-r:change-list-label( Reloading the list )+reload(git ls-files 2>/dev/null || fd --type f --hidden --follow --exclude .git --strip-cwd-prefix)' \
    "$@"
}

# fe [query] — fuzzy-pick a file with a bat preview and open it in $EDITOR.
fe() {
  local file
  file=$(fzf --query="${1-}" --preview 'bat --color=always --style=numbers --line-range=:500 {}') || return
  "${EDITOR:-nvim}" "$file"
}

# wifipass [ssid] — password for the current (or named) network. Wi-Fi keys live
# in the root-only System keychain; networks joined without admin rights land in
# the login keychain instead, whose read triggers a GUI auth prompt.
# SSID lookup mirrors sketchybar's plugins/wifi.sh: `networksetup
# -getairportnetwork` broke in macOS 14.4, and since 15.6 `ipconfig getsummary`
# prints <redacted> unless the terminal has Location Services permission.
wifipass() {
  local ssid=$1

  if [[ -z $ssid ]]; then
    local iface=$(networksetup -listallhardwareports 2>/dev/null |
      awk '/Hardware Port: Wi-Fi/{getline; print $2; exit}')
    ssid=$(ipconfig getsummary "${iface:-en0}" 2>/dev/null | awk -F' SSID : ' '/ SSID : / {print $2; exit}')
  fi

  if [[ -z $ssid || $ssid == '<redacted>' ]]; then
    print -u2 "wifipass: macOS hides the current SSID without Location Services permission — pass it explicitly: wifipass <ssid>"
    return 1
  fi

  sudo security find-generic-password -wa "$ssid" /Library/Keychains/System.keychain 2>/dev/null \
    || security find-generic-password -wa "$ssid"
}
