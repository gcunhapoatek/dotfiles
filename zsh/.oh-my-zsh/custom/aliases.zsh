# fzfprev [fzf options] — file picker with a bat preview, file type header and
# checksum footer. ctrl-r narrows the list to git-tracked files (all files
# outside a repo).
fzfprev() {
  fzf --style full \
    --border \
    --ghost 'Type in your query' \
    --border-label ' FZF PREVIEW ' --input-label ' Input ' --header-label ' File Type ' \
    --footer-label ' Hashes ' \
    --preview 'bat --color=always --style=numbers {}' \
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
    --bind 'ctrl-r:change-list-label( Reloading the list )+reload(git ls-files 2>/dev/null || find . -type f -not -path "./.git/*")' \
    "$@"
}

alias aliases="bat $ZSH_CUSTOM/aliases.zsh"
alias reload='exec zsh'
alias lg="lazygit"
alias v='nvim'

# File operations
alias mkdir="mkdir -p"

# eza listings — replace oh-my-zsh's ls-based ll/la (custom/ loads after lib/)
alias ll='eza --long --group-directories-first --header --git --icons=auto'
alias la='ll --all'
alias le='la'
alias lt='eza --tree --level=2 --icons=auto --git-ignore'

# fe [query] — fuzzy-pick a file with a bat preview and open it in $EDITOR.
fe() {
  local file
  file=$(fzf --query="${1-}" --preview 'bat --color=always --style=numbers {}') || return
  "${EDITOR:-nvim}" "$file"
}

# Network shortcuts
alias myip="curl https://ipecho.net/plain"
alias ports='lsof -nP -iTCP -sTCP:LISTEN'
alias flushdns='sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder'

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

# Utility aliases
alias path='print -rl -- $path'
alias now="date +'%Y-%m-%d %H:%M:%S'"
alias weather="curl https://wttr.in"
# bat's theme/syntax cache is version-bound; rebuild it or bat errors after an upgrade.
alias brewup='brew update && brew upgrade && brew cleanup && bat cache --build'
alias watchlog='log stream --style syslog --color always | bat --paging=never -l log'

# Skip to another random wallpaper. macOS has no "next" command for its
# folder shuffle, but restarting WallpaperAgent (launchd relaunches it) makes
# it pick a new image while keeping the shuffle settings.
alias nextwall='killall WallpaperAgent'
