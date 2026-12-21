alias aliases="bat $ZSH_CUSTOM/aliases.zsh"
alias functions="bat $ZSH_CUSTOM/functions.zsh"
alias reload='exec zsh'
alias lg="lazygit"
alias v='nvim'

# File operations
alias mkdir="mkdir -p"

# eza listings. l and lsa exist only to shadow oh-my-zsh's ls-based versions
# from lib/directories.zsh (custom/ loads after lib/).
alias ll='eza --long --group-directories-first --header --git --icons=auto'
alias la='ll --all'
alias l='la'
alias lsa='la'
alias lt='eza --tree --level=2 --icons=auto --git-ignore'

# Network shortcuts
alias myip="curl https://ipecho.net/plain"
alias ports='lsof -nP -iTCP -sTCP:LISTEN'
alias flushdns='sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder'

# Utility aliases
alias path='print -rl -- $path'
alias now="date +'%Y-%m-%d %H:%M:%S'"
alias weather="curl -m 10 https://wttr.in"
alias brewup='brew update && brew upgrade && brew cleanup'
alias watchlog='log stream --style syslog | bat --paging=never -l log'

# Skip to another random wallpaper. macOS has no "next" command for its
# folder shuffle, but restarting WallpaperAgent (launchd relaunches it) makes
# it pick a new image while keeping the shuffle settings.
alias nextwall='killall WallpaperAgent'
