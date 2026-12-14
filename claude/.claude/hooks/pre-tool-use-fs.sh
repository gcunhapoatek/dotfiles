#!/usr/bin/env bash
# Global PreToolUse hook (matcher: Write|Edit|NotebookEdit).
# Blocks edits to credential stores, private keys, env/secret data files, the
# per-machine *.local overrides, and any path nested under a secrets directory.
# Read-side blocking lives in settings.json permissions.deny.
#
# Also blocks edits to the live Claude config under ~/.claude (settings.json,
# settings.local.json, statusline.sh, hooks/) so a session can't switch off its
# own guards. That rule uses the path as given with `..` collapsed but symlinks
# NOT resolved: ~/.claude/hooks/* are symlinks into this repo, and edits belong
# in the repo copy (claude/.claude/...), where git shows the change.
#
# Paths are checked both as given and canonicalized (`..` collapsed, symlinks
# in the existing prefix resolved), and compared lowercased because APFS is
# case-insensitive — otherwise `~/x/../.ssh/config` or `~/.SSH/config` slip by.

set -euo pipefail
# Only exit 2 blocks. Map any internal failure (bad payload, missing jq, a
# crashed helper) to it so the call fails closed even without onFailure.
trap 'echo "pre-tool-use-fs.sh: internal error, failing closed" >&2; exit 2' ERR

payload="$(cat)"
path="$(printf '%s' "$payload" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')"
[[ -z "$path" ]] && exit 0

block() {
  printf 'Blocked by ~/.claude/hooks/pre-tool-use-fs.sh: %s\n' "$1" >&2
  printf 'Path: %s\n' "$path" >&2
  exit 2
}

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# Collapse `.`/`..` lexically, then resolve symlinks on the longest existing
# prefix; the file itself may not exist yet (Write creates it). Write/Edit
# always pass an absolute file_path.
canonical() {
  perl -MCwd=abs_path -e '
    my $p = shift;
    my @parts;
    for (split m{/}, $p) {
      next if $_ eq "" || $_ eq ".";
      if ($_ eq "..") { pop @parts } else { push @parts, $_ }
    }
    my @rest;
    while (@parts) {
      my $prefix = "/" . join("/", @parts);
      if (-e $prefix) {
        my $real = abs_path($prefix);
        $real = "" if $real eq "/";
        print $real, map({ "/$_" } @rest);
        exit;
      }
      unshift @rest, pop @parts;
    }
    print @rest ? join("", map({ "/$_" } @rest)) : "/";
  ' "$1"
}

# Collapse `.`/`..` only; symlinks stay as written (see header).
lexical() {
  perl -e '
    my @parts;
    for (split m{/}, shift) {
      next if $_ eq "" || $_ eq ".";
      if ($_ eq "..") { pop @parts } else { push @parts, $_ }
    }
    print "/", join("/", @parts);
  ' "$1"
}

home="$(lower "${HOME%/}")"

check_live_config() {
  case "$(lower "$1")" in
  "$home"/.claude/settings.json | "$home"/.claude/settings.local.json | \
    "$home"/.claude/statusline.sh | "$home"/.claude/hooks | "$home"/.claude/hooks/*)
    block "edit to live Claude config; change the claude/.claude copy in the dotfiles repo"
    ;;
  esac
}

check() {
  local p base
  p="$(lower "$1")"
  base="${p##*/}"

  # Credential stores and per-machine secret overrides.
  case "$p" in
  "$home"/.ssh | "$home"/.gnupg | "$home"/.aws | "$home"/.okta | \
    "$home"/.config/gcloud | "$home"/.azure | "$home"/.kube | \
    "$home"/.ssh/* | "$home"/.gnupg/* | "$home"/.aws/* | "$home"/.okta/* | \
    "$home"/.config/gcloud/* | "$home"/.azure/* | "$home"/.kube/* | \
    "$home"/.config/gh/hosts.yml | "$home"/.docker/config.json | "$home"/.npmrc | \
    "$home"/.git-credentials | "$home"/.config/git/credentials | "$home"/.pgpass | \
    "$home"/.vault-token | "$home"/.terraform.d/credentials.tfrc.json | \
    "$home"/.claude/.credentials.json*)
    block "edit to credential store"
    ;;
  "$home"/.zshrc.local | "$home"/.zprofile.local | "$home"/.gitconfig.local)
    block "edit to per-machine secrets override"
    ;;
  */.netrc)
    block "edit to .netrc"
    ;;
  esac

  # Private key file extensions / known names. Docs that merely mention a key
  # name (id_rsa_rotation.md) are fine.
  case "$base" in
  *.pem | *.key | *.p12 | *.pfx) block "edit to private key file" ;;
  *.md | *.txt | *.rst | *.adoc) ;;
  *id_rsa* | *id_ed25519* | *id_ecdsa* | *id_dsa*) block "edit to private key file" ;;
  esac

  # Nested-secret directories.
  case "$p/" in
  */secrets/* | */.secrets/* | */.vault/*)
    block "edit inside a secrets directory"
    ;;
  esac

  # Allowlist: committed env templates and CI build-config env files.
  case "$p" in
  */.github/config/*.env) return 0 ;;
  esac
  case "$base" in
  .env.example | .env.sample | .env.template) return 0 ;;
  esac

  # Env / secret data files. Source files that merely mention secrets in
  # their name (secrets.ts, credentials.py) are fine.
  case "$base" in
  .env | .env.* | *.env | .envrc | *.secret | *.secrets | *.kdbx)
    block "edit to env/secrets file"
    ;;
  secrets.* | credentials.*)
    case "${base##*.}" in
    json | yaml | yml | toml | env | ini | txt | xml) block "edit to secrets data file" ;;
    esac
    ;;
  esac
  return 0
}

check_live_config "$(lexical "$path")"
check "$path"
check "$(canonical "$path")"
exit 0
