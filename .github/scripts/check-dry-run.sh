#!/usr/bin/env bash
set -euo pipefail

repo_root="${1:-.}"
cd "$repo_root"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

tmp_init_cfg="$tmp_dir/init-chezmoi.toml"
tmp_cfg="$tmp_dir/chezmoi.toml"
tmp_cache="$tmp_dir/cache"
tmp_state="$tmp_dir/chezmoistate.boltdb"
tmp_dest="$tmp_dir/home"
mkdir -p "$tmp_dest"
: > "$tmp_init_cfg"

json_dest="${tmp_dest//\\/\\\\}"
json_dest="${json_dest//\"/\\\"}"

chezmoi_args=(
  --source .
  --cache "$tmp_cache"
  --persistent-state "$tmp_state"
  --destination "$tmp_dest"
  --refresh-externals=never
)

SMOKE=1 chezmoi "${chezmoi_args[@]}" --config "$tmp_init_cfg" \
  execute-template --init --file -- home/.chezmoi.toml.tmpl \
  > "$tmp_cfg"

SMOKE=1 chezmoi "${chezmoi_args[@]}" --config "$tmp_cfg" \
  --exclude=externals \
  --override-data "{\"testing\":true,\"chezmoi\":{\"homeDir\":\"$json_dest\"}}" \
  apply --dry-run --force --no-pager
