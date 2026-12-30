# fox-mini.zsh-theme
# Fox-derived two-line frame prompt. Colors via ANSI names so the theme
# inherits the terminal's active palette.
#
# Line 1: ┌─[user]─(cwd)─(<branch> branch ✓)
# Line 2: └<x> exit <gear> jobs ->
#
# The exit code shows only after a failure, the job count only while background
# jobs exist. Path truncates to last 3 segments with leading ellipsis past 4 deep.
# Requires a Nerd Font. Icons are escapes because literal glyphs get lost in
# edits; keep the space after each so Ghostty draws it full size.
# oh-my-zsh enables PROMPT_SUBST, so $(git_prompt_info) re-evaluates per redraw.

typeset -g FOX_ICON_BRANCH=$'\ue0a0'
typeset -g FOX_ICON_FAIL=$'\uf00d'
typeset -g FOX_ICON_JOBS=$'\uf013'

PROMPT='%F{cyan}┌─[%B%F{white}%n%b%F{cyan}]─(%F{magenta}%(5~.…/%3~.%~)%F{cyan})$(git_prompt_info)
%F{cyan}└%(?..%F{red}${FOX_ICON_FAIL} %? )%(1j.%F{yellow}${FOX_ICON_JOBS} %j .)%F{cyan}->%f '

ZSH_THEME_GIT_PROMPT_PREFIX="%F{cyan}─(%F{yellow}${FOX_ICON_BRANCH} "
ZSH_THEME_GIT_PROMPT_SUFFIX="%F{cyan})%f"
ZSH_THEME_GIT_PROMPT_DIRTY=" %F{red}✗"
ZSH_THEME_GIT_PROMPT_CLEAN=" %F{green}✓"
