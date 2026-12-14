#!/usr/bin/env bash
set -euo pipefail

repo_root="${1:-.}"
cd "$repo_root"

shopt -s nullglob
scripts=(
  install.sh
  setup-keychain.sh
  utils.sh
  .github/scripts/*.sh
  tests/unit/*.bats
)
bash_tmpls=(
  home/.chezmoiscripts/run_*.tmpl
  home/dot_bash_profile.tmpl
  home/dot_bashrc.tmpl
)
zsh_tmpls=(
  home/dot_zshenv.tmpl
  home/dot_zprofile.tmpl
  home/dot_zshrc.tmpl
  home/dot_zlogout.tmpl
)

if [[ "${#scripts[@]}" -eq 0 ]]; then
  echo "No shell scripts found to lint" >&2
  exit 1
fi

shellcheck "${scripts[@]}"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
darwin_cfg="$tmp_dir/chezmoi-darwin.toml"
raven_cfg="$tmp_dir/chezmoi-raven.toml"

SMOKE=1 chezmoi --source . --refresh-externals=never \
  execute-template --init \
  --override-data '{"testing":true,"chezmoi":{"os":"darwin","arch":"arm64","hostname":"mac-studio-m5"}}' \
  --file -- home/.chezmoi.toml.tmpl \
  > "$darwin_cfg"

SMOKE=1 chezmoi --source . --refresh-externals=never \
  execute-template --init \
  --override-data '{"testing":true,"chezmoi":{"os":"linux","arch":"amd64","hostname":"raven01"}}' \
  --file -- home/.chezmoi.toml.tmpl \
  > "$raven_cfg"

darwin_override='{"chezmoi":{"os":"darwin","arch":"arm64"}}'
raven_override='{"chezmoi":{"os":"linux","arch":"amd64"}}'

for tmpl in "${bash_tmpls[@]}"; do
  echo "ShellCheck (darwin): $tmpl"
  SMOKE=1 chezmoi --source . --config "$darwin_cfg" \
    --refresh-externals=never execute-template \
    --override-data "$darwin_override" --file -- "$tmpl" \
    | shellcheck -s bash -

  case "$tmpl" in
    *homebrew*|*notion*|*setup-ssh-keys*)
      ;;
    *)
      echo "ShellCheck (raven): $tmpl"
      SMOKE=1 chezmoi --source . --config "$raven_cfg" \
        --refresh-externals=never execute-template \
        --override-data "$raven_override" --file -- "$tmpl" \
        | shellcheck -s bash -
      ;;
  esac
done

for tmpl in "${zsh_tmpls[@]}"; do
  echo "zsh -n (darwin): $tmpl"
  SMOKE=1 chezmoi --source . --config "$darwin_cfg" \
    --refresh-externals=never execute-template \
    --override-data "$darwin_override" --file -- "$tmpl" \
    | zsh -n

  if [[ "$tmpl" != *dot_zlogout.tmpl ]]; then
    echo "zsh -n (raven): $tmpl"
    SMOKE=1 chezmoi --source . --config "$raven_cfg" \
      --refresh-externals=never execute-template \
      --override-data "$raven_override" --file -- "$tmpl" \
      | zsh -n
  fi
done
