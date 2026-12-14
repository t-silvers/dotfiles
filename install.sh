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
branch=
oflag=
while getopts :b:g:o opt; do
	case $opt in
		b) branch="$OPTARG" ;;
		g) ghname="$OPTARG" ;;
		o) oflag=1 ;;
		:|?) usage "-g GITHUB_USERNAME [-b BRANCH] [-o]" ;;
	esac >&2
done
shift "$((OPTIND - 1))"
if [ "$#" -ne 0 ]; then
	usage "-g GITHUB_USERNAME [-b BRANCH] [-o]"
fi
if [ ! "$ghname" ]; then
	usage "-g GITHUB_USERNAME [-b BRANCH] [-o]"
fi
if [ "$oflag" ]; then
	info "Using chezmoi init --one-shot"
fi

check_xdg_home_dirs

command -v curl &> /dev/null || err "curl not found"
info "$(type curl)"
info "Args: GITHUB_USERNAME=$ghname"

info "Running on $(uname -s)"
if [ "$(uname)" = 'Darwin' ]; then
	if ! xcode-select -p &> /dev/null; then
		warn "Xcode Command Line Tools not found"
		info "Starting Xcode Command Line Tools installer"
		xcode-select --install || true
		err "Complete Xcode Command Line Tools installation, then re-run install.sh."
	else
		info "Found Xcode Command Line Tools ($(xcode-select -p))"
	fi
fi

chezmoi_init_args=(init)
if [ "$oflag" ]; then
	chezmoi_init_args+=(--one-shot)
else
	chezmoi_init_args+=(--apply)
fi
if [ -n "$branch" ]; then
	info "Using branch: $branch"
	chezmoi_init_args+=(--branch "$branch")
fi
chezmoi_init_args+=(-- "$ghname")

if [[ ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
	export PATH="$HOME/.local/bin:$PATH"
fi

(cd "$HOME"
if ! command -v chezmoi &> /dev/null; then
	warn "Chezmoi not found"
	info "Installing Chezmoi to $HOME/.local/bin and initializing dotfiles"
	mkdir -p "$HOME/.local/bin"
	installer="$(curl -fsLS https://get.chezmoi.io)"
	[ -n "$installer" ] || err "Failed to download chezmoi installer."
	sh -c "$installer" -- -b "$HOME/.local/bin" "${chezmoi_init_args[@]}"
else
	info "$(type chezmoi)"
	info "Initializing dotfiles"
	chezmoi "${chezmoi_init_args[@]}"
fi
)

info "Restarting shell"
exec "${SHELL:-/bin/sh}" -l
