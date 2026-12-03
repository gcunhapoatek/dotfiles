# fox-mini.zsh-theme
# Fox-derived two-line frame prompt. Colors via ANSI names so the theme
# inherits the terminal's active palette.
#
# Line 1: ╭─ [user ─ ]cwd[ ─  branch ✗][ ─ code ↵]
# Line 2: ╰─❯
#
# The user segment shows only over SSH or as root. The exit code sits on
# line 1 so the input column never moves. Path truncates to last 3 segments
# with leading ellipsis past 4 deep.
# Requires a Nerd Font (for the  branch glyph).
# oh-my-zsh enables PROMPT_SUBST, so $(git_prompt_info) re-evaluates per redraw.

if [[ -n $SSH_CONNECTION || $EUID -eq 0 ]]; then
  _fox_mini_user='%B%F{white}%n%b%F{cyan} ─ '
else
  _fox_mini_user=''
fi

PROMPT='%F{cyan}╭─ ${_fox_mini_user}%F{magenta}%(5~.…/%3~.%~)%F{cyan}$(git_prompt_info)%(?.. ─ %F{red}%? ↵%F{cyan})
%F{cyan}╰─❯%f '

ZSH_THEME_GIT_PROMPT_PREFIX=" ─ %F{yellow} "
ZSH_THEME_GIT_PROMPT_SUFFIX="%F{cyan}"
ZSH_THEME_GIT_PROMPT_DIRTY=" %F{red}✗"
ZSH_THEME_GIT_PROMPT_CLEAN=""

# Blank line between prompts, but not above the first (keeps it flush under fastfetch).
_fox_mini_spacer() {
  [[ -n $_fox_mini_drawn ]] && print
  _fox_mini_drawn=1
}
autoload -Uz add-zsh-hook
add-zsh-hook precmd _fox_mini_spacer
