#!/usr/bin/env bash
set -euo pipefail

# Prime or refresh OSV offline vulnerability databases into osv-scanner v2's
# local cache directory ($OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY/osv-scalibr).
# Invoked automatically by mise's osv-scanner postinstall hook and safe to
# re-run manually anytime (uses HTTP If-Modified-Since for fast no-op checks).

if ! command -v curl > /dev/null 2>&1; then
    printf 'sync-osv-db: curl not found on PATH\n' >&2
    exit 1
fi

cache_root="${OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY:-${XDG_CACHE_HOME:-$HOME/.cache}/osv-scanner}"
db_root="$cache_root/osv-scalibr"
ecosystems_raw="${OSV_OFFLINE_ECOSYSTEMS:-PyPI crates.io Go npm}"

read -r -a ecosystems <<< "$ecosystems_raw"

tmp_files=()
cleanup() {
    if [ "${#tmp_files[@]}" -gt 0 ]; then
        rm -f "${tmp_files[@]}"
    fi
}
trap cleanup EXIT

for eco in "${ecosystems[@]}"; do
    [ -n "$eco" ] || continue
    eco_dir="$db_root/$eco"
    dest="$eco_dir/all.zip"
    mkdir -p "$eco_dir"
    tmp="$(mktemp "$eco_dir/.all.zip.XXXXXX")"
    tmp_files+=("$tmp")
    url="https://osv-vulnerabilities.storage.googleapis.com/$eco/all.zip"
    if [ -s "$dest" ]; then
        curl -fsSL -z "$dest" -o "$tmp" "$url"
    else
        curl -fsSL -o "$tmp" "$url"
    fi
    if [ -s "$tmp" ]; then
        mv -f "$tmp" "$dest"
    else
        rm -f "$tmp"
    fi
done

printf 'sync-osv-db: synced ecosystems (%s) into %s\n' "$ecosystems_raw" "$db_root"
