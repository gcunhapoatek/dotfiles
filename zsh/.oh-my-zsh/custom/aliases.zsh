alias le="eza --long --group-directories-first -a --modified --header --git --icons"
alias fzfprev="fzf --style full \
    --border  \
    --ghost 'Type in your query' \
    --border-label ' FZF PREVIEW ' --input-label ' Input ' --header-label ' File Type ' \
    --footer-label ' MD5 Hash ' \
    --preview 'bat --color=always --style=numbers {}' \
    --bind 'result:bg-transform-list-label:
        if [[ -z \$FZF_QUERY ]]; then
          echo \" \$FZF_MATCH_COUNT items \"
        else
          echo \" \$FZF_MATCH_COUNT matches for [\$FZF_QUERY] \"
        fi
        ' \
    --bind 'focus:bg-transform-preview-label:[[ -n {} ]] && printf \" Previewing [%s] \" {}' \
    --bind 'focus:+bg-transform-header:[[ -n {} ]] && file --brief {}' \
    --bind 'focus:+bg-transform-footer:if [[ -n {} ]]; then
              echo \"MD5:    \$(md5sum < {})\"
              echo \"SHA1:   \$(sha1sum < {})\"
              echo \"SHA256: \$(sha256sum < {})\"
            fi' \
    --bind 'ctrl-r:change-list-label( Reloading the list )+reload(sleep 2; git ls-files)'"
alias aliases="bat $ZSH_CUSTOM/aliases.zsh"
alias reload="clear && source ~/.zshrc"
alias lg="lazygit"

# File operations
alias mkdir="mkdir -p"

# Network shortcuts
alias myip="curl http://ipecho.net/plain"

# wifipass [ssid] — password for the current (or named) network. Wi-Fi keys live
# in the root-only System keychain; networks joined without admin rights land in
# the login keychain instead, whose read triggers a GUI auth prompt.
wifipass() {
  local ssid=${1:-$(networksetup -getairportnetwork en0 2>/dev/null | sed -n 's/^Current Wi-Fi Network: //p')}

  if [[ -z $ssid ]]; then
    print -u2 "wifipass: could not determine the current SSID — pass one explicitly"
    return 1
  fi

  sudo security find-generic-password -wa "$ssid" /Library/Keychains/System.keychain 2>/dev/null \
    || security find-generic-password -wa "$ssid"
}

# Utility aliases
alias path="echo $PATH | tr ':' '\n'"
alias now="date +'%Y-%m-%d %H:%M:%S'"
alias weather="curl wttr.in"
alias watchlog='log stream --style syslog --color always | bat --paging=never -l log'

# Skip to another random wallpaper. macOS has no "next" command for its
# folder shuffle, but restarting WallpaperAgent (launchd relaunches it) makes
# it pick a new image while keeping the shuffle settings.
alias nextwall='killall WallpaperAgent'
