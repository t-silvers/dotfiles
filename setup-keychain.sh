#!/usr/bin/env bash

set -euo pipefail

# shellcheck disable=SC1091
source "$CHEZMOI_SOURCE_DIR/../utils.sh"

[ "${SMOKE:=0}" = 1 ] && exit 0

if [ $# -lt 1 ]; then
    usage "username:service1 username:service2..."
fi
info "Args: $*"
info "Running on $(uname -s)"
if [ "$(uname -s)" != "Darwin" ]; then
    warn "Keychain is only available on macOS/Darwin. Exiting."
    exit 0
fi
command -v security &> /dev/null || err "security not found."
info "$(type security)"

for pair in "$@"; do
    if [[ ! $pair =~ ^([^:]+):(.+)$ ]]; then
        usage "username:service1 username:service2..."
    fi
    account="${BASH_REMATCH[1]}"
    service="${BASH_REMATCH[2]}"
    if security find-generic-password -a "$account" -s "$service" &> /dev/null; then
        info "Found account '$account' with service '$service' in keychain. Doing nothing."
        continue
    fi
    info "Adding account '$account' for service '$service' to keychain."
    security add-generic-password -a "$account" -s "$service" -w
done
