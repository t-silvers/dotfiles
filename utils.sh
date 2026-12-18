#!/usr/bin/env bash

log() {
    printf '%s [%s] (%s) %s\n' \
    "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
    "${level+$level}" \
    "${0##*/}" \
    "$*" \
    >&2
}
err() { level="ERROR" log "$*"; exit 1; }
info() { level="INFO" log "$*"; }
warn() { level="WARNING" log "$*"; }
usage() { err "usage: ${0##*/} $*"; }

have_sudo() {
    [ "${EUID:-${UID}}" = "0" ] && return 0
    if ! command -v sudo &> /dev/null; then
        warn "sudo not found; user ${USER:-unknown} does not have sudo access"
        return 1
    fi
    if ! sudo -p "Check sudo access. Password: " -v; then
        warn "User ${USER:-unknown} does not have sudo access"
        return 1
    fi
    info "User ${USER:-unknown} has sudo"
}
