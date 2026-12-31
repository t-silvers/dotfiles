#!/usr/bin/env bash
#
# Install chezmoi and your dotfiles on a new machine
#
# Adapted from
# `chezmoi generate install-init-shell.sh $GITHUB_USERNAME`
#
# On using --apply vs. --one-shot:
# https://www.chezmoi.io/user-guide/daily-operations/#install-chezmoi-and-your-dotfiles-on-a-new-machine-with-a-single-command
#
set -euo pipefail

# shellcheck disable=SC1091
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/utils.sh"

ghname=
init_mode=--apply
while getopts :g:o opt; do
  case $opt in
    g) ghname="$OPTARG" ;;
    o) init_mode=--one-shot ;;
    : | ?) usage "[-g GITHUB_USERNAME] [-o]" ;;
  esac >&2
done
shift "$((OPTIND - 1))"
if [ "$#" -ne 0 ]; then
  usage "[-g GITHUB_USERNAME] [-o]"
fi
if [ ! "$ghname" ]; then
  usage "[-g GITHUB_USERNAME]"
fi
if [ "$init_mode" = --one-shot ]; then
  info "Using chezmoi init --one-shot"
fi

command -v curl &>/dev/null || err "curl not found"
info "$(type curl)"
url="https://api.github.com/users/$ghname"
error="GitHub user $ghname not found"
# Use --out-null instead of -o if curl >= 8.16
code="$(curl -s -w '%{response_code}\n' "$url" -o /dev/null)" ||
  err "$error (curl exit $?)."
if [ "$code" != "200" ]; then
  err "$error (HTTP $code)."
fi
info "Args: GITHUB_USERNAME=$ghname"

info "Running on $(uname -s)"
if [ "$(uname)" = 'Darwin' ]; then
  if ! xcode-select -p &>/dev/null; then
    warn "Xcode Command Line Tools not found"
    info "Starting Xcode Command Line Tools installer"
    xcode-select --install || true
    err "Complete Xcode Command Line Tools installation, then re-run install.sh."
  else
    info "Found Xcode Command Line Tools ($(xcode-select -p))"
  fi
fi

(
  cd "$HOME"
  if ! command -v chezmoi &>/dev/null; then
    warn "Chezmoi not found"
    info "Installing Chezmoi to $HOME/.local/bin and initializing dotfiles"
    mkdir -p "$HOME/.local/bin"
    sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "$HOME/.local/bin" init "$init_mode" "$ghname"
  else
    info "$(type chezmoi)"
    info "Initializing dotfiles"
    chezmoi init "$init_mode" "$ghname"
  fi
)

info "Restarting shell"
exec "${SHELL:-/bin/sh}" -l
