#!/usr/bin/env bash
set -euo pipefail

# Sync curated, cleanly-filtered Opengrep rule packs (Trail of Bits + Opengrep
# community language subdirs) into XDG_DATA_HOME/opengrep-rules for offline SAST.
# Invoked automatically by mise's opengrep postinstall hook and safe to re-run
# manually anytime.

if ! command -v git > /dev/null 2>&1; then
    printf 'sync-opengrep-rules: git not found on PATH\n' >&2
    exit 1
fi

data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
cache_home="${XDG_CACHE_HOME:-$HOME/.cache}"
rules_root="${OPENGREP_RULES_DIR:-$data_home/opengrep-rules}"
repos_root="$cache_home/opengrep-rules-repos"

sync_sparse_repo() {
    local name="$1"
    local url="$2"
    shift 2
    local repo_dir="$repos_root/$name"
    mkdir -p "$repos_root"
    if [ ! -d "$repo_dir/.git" ]; then
        rm -rf "$repo_dir"
        git clone --quiet --depth 1 --filter=blob:none --sparse "$url" "$repo_dir"
    fi
    git -C "$repo_dir" sparse-checkout set --cone "$@"
    git -C "$repo_dir" fetch --quiet --depth 1 origin main
    git -C "$repo_dir" reset --quiet --hard origin/main
}

stage_clean_pack() {
    local src_dir="$1"
    local dst_dir="$2"
    shift 2
    mkdir -p "$dst_dir"
    local subdir
    for subdir in "$@"; do
        if [ -d "$src_dir/$subdir" ]; then
            cp -R "$src_dir/$subdir" "$dst_dir/$subdir"
        fi
    done
    find "$dst_dir" -type f ! -name '*.yml' ! -name '*.yaml' -delete
}

tob_dirs=(generic go hcl javascript jvm python rs ruby swift yaml)
og_dirs=(bash dockerfile generic go javascript python rust typescript yaml)

sync_sparse_repo trailofbits https://github.com/trailofbits/semgrep-rules.git "${tob_dirs[@]}"
sync_sparse_repo opengrep-rules https://github.com/opengrep/opengrep-rules.git "${og_dirs[@]}"

mkdir -p "$rules_root"
staging="$(mktemp -d "$rules_root/.staging.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

stage_clean_pack "$repos_root/trailofbits" "$staging/trailofbits" "${tob_dirs[@]}"
stage_clean_pack "$repos_root/opengrep-rules" "$staging/opengrep-rules" "${og_dirs[@]}"

for pack in trailofbits opengrep-rules; do
    backup="$rules_root/.prev-$pack.$$"
    rm -rf "$backup"
    if [ -e "$rules_root/$pack" ]; then
        mv "$rules_root/$pack" "$backup"
    fi
    mv "$staging/$pack" "$rules_root/$pack"
    rm -rf "$backup"
done

printf 'sync-opengrep-rules: synced packs into %s\n' "$rules_root"
