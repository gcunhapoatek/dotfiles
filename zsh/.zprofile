eval "$(/opt/homebrew/bin/brew shellenv)"

path=("$HOME/.local/bin" $path)

# Re-prepend nvm's default node and SDKMAN's candidates (both defined in
# .zshenv): /etc/zprofile's path_helper and brew shellenv above pushed them
# behind system/Homebrew dirs, where a brew node or the /usr/bin/java stub
# would shadow them.
nvm-prepend-default-bin
sdkman-prepend-candidates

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
