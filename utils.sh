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

_xdg_resolve_path() {
    local p="$1" tail=""
    while [ "$p" != "/" ] && [ "${p%/}" != "$p" ]; do
        p="${p%/}"
    done
    while [ ! -e "$p" ] && [ "$p" != "/" ] && [ "$p" != "." ]; do
        tail="/${p##*/}$tail"
        case "$p" in
            */*)
                p="${p%/*}"
                while [ "$p" != "/" ] && [ "${p%/}" != "$p" ]; do
                    p="${p%/}"
                done
                [ -n "$p" ] || p="/"
                ;;
            *)
                p="."
                ;;
        esac
    done
    if [ -d "$p" ]; then
        p="$(cd -- "$p" && pwd -P)"
    fi
    if [ "$p" = "/" ] && [ -z "$tail" ]; then
        printf '/\n'
    else
        printf '%s%s\n' "${p%/}" "$tail"
    fi
}

check_xdg_home_dirs() {
    local -a conflicts=() conflict_vars=()
    local pair var suffix actual expected

    for pair in \
        "XDG_CONFIG_HOME:.config" \
        "XDG_DATA_HOME:.local/share" \
        "XDG_STATE_HOME:.local/state"; do
        var="${pair%%:*}"
        suffix="${pair#*:}"
        actual="${!var:-}"
        [ -n "$actual" ] || continue
        expected="${HOME%/}/$suffix"
        if [ "$(_xdg_resolve_path "$actual")" = "$(_xdg_resolve_path "$expected")" ]; then
            continue
        fi
        conflicts+=("$var=$actual (expected $expected)")
        conflict_vars+=("$var")
    done

    if [ "${#conflicts[@]}" -gt 0 ]; then
        err "Conflicting XDG environment detected: ${conflicts[*]}. These dotfiles deploy to \$HOME/.config and \$HOME/.local/{share,state}; run 'unset ${conflict_vars[*]}' before setup."
    fi
}
