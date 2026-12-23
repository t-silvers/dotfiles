#!/usr/bin/env bash
set -euo pipefail

repo_root="${1:-.}"
cd "$repo_root"

shopt -s nullglob
scripts=(
  install.sh
  setup-keychain.sh
  utils.sh
  home/.chezmoiscripts/run_before_01-backup-dotfiles.sh
  home/dot_config/mise/hooks/executable_*.sh
  .github/scripts/*.sh
  tests/unit/*.bats
)
shellcheck --norc "${scripts[@]}"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
tmp_init_cfg="$tmp_dir/init-chezmoi.toml"
tmp_cfg="$tmp_dir/chezmoi.toml"
tmp_cache="$tmp_dir/cache"
tmp_state="$tmp_dir/chezmoistate.boltdb"
tmp_dest="$tmp_dir/home"
mkdir -p "$tmp_dest"
: > "$tmp_init_cfg"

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

for tmpl in home/.chezmoiscripts/run_*.tmpl home/dot_bash{_profile,rc}.tmpl; do
  echo "ShellCheck: $tmpl"
  SMOKE=1 chezmoi "${chezmoi_args[@]}" --config "$tmp_cfg" \
    execute-template --file -- "$tmpl" \
    | shellcheck --norc -s bash -
done

for tmpl in home/dot_{zshenv,zprofile,zshrc,zlogout}.tmpl; do
  echo "zsh -n: $tmpl"
  SMOKE=1 chezmoi "${chezmoi_args[@]}" --config "$tmp_cfg" \
    execute-template --file -- "$tmpl" \
    | zsh -f -n
done
