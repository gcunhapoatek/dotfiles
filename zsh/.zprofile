eval "$(/opt/homebrew/bin/brew shellenv)"

path=("$HOME/.local/bin" $path)

# Re-prepend nvm's default node (defined in .zshenv): /etc/zprofile's
# path_helper and brew shellenv above pushed it behind system/Homebrew dirs,
# where a brew-installed node would shadow it.
nvm-prepend-default-bin

# AWS / oktoast defaults (written by the oktoast installer). Kept above the
# .local block so per-machine overrides win.
export AWS_REGION="us-east-1"
export OKTOAST_AUTH_METHOD="saml"
export AWS_PROFILE="default"

# Per-machine overrides: secrets, work-specific paths, host quirks.
# Not tracked in the dotfiles repo.
if [[ -f ~/.zprofile.local ]]; then
  source ~/.zprofile.local
fi
