#!/usr/bin/env bats

bats_require_minimum_version 1.11.0

setup_file() {
    export ROOT
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    export SMOKE=1
    export CHEZMOI_CFG="$BATS_FILE_TMPDIR/chezmoi.toml"
    chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$CHEZMOI_CFG"
}

@test "chezmoi normalizes cluster hostnames and gates Mac/cluster managed targets" {
    run -0 chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"chezmoi":{"os":"linux","hostname":"raven01"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl"
    [[ "$output" == *'hostname = "raven"'* ]]
    [[ "$output" == *'owner = "mpcdf"'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' managed
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.apm/apm.yml'* ]]
    [[ "$output" == *'.codex/hooks.json'* ]]
    [[ "$output" == *'.gemini/config/hooks.json'* ]]
    [[ "$output" == *'.config/mise/conf.d/10-macos-packages.toml'* ]]
    [[ "$output" != *'.config/mise/conf.d/20-macos-extra-apps.toml'* ]]
    [[ "$output" != *'.config/homebrew'* ]]
    [[ "$output" != *'.gemini/config/skills.json'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"macbook-pro-m4","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' managed
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.apm/apm.yml'* ]]
    [[ "$output" == *'.codex/hooks.json'* ]]
    [[ "$output" == *'.gemini/config/hooks.json'* ]]
    [[ "$output" == *'.config/mise/conf.d/10-macos-packages.toml'* ]]
    [[ "$output" == *'.config/mise/conf.d/20-macos-extra-apps.toml'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"work-mac","owner":"mpiib","havesudo":true,"chezmoi":{"os":"darwin"}}' managed
    [[ "$output" != *'.config/nono'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"raven","owner":"mpcdf","havesudo":false,"shell":"bash","chezmoi":{"os":"linux"}}' managed
    [[ "$output" != *'.config/nono'* ]]
    [[ "$output" != *'.apm'* ]]
    [[ "$output" != *'.codex'* ]]
    [[ "$output" != *'.gemini'* ]]
    [[ "$output" != *'.config/homebrew'* ]]
    [[ "$output" != *'.config/mise/conf.d'* ]]
    [[ "$output" != *'.netrc'* ]]
    [[ "$output" != *'Developer'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]
}

@test "chezmoi apply --dry-run succeeds offline for macOS and Linux cluster profiles" {
    local dest="$BATS_TEST_TMPDIR/home"
    mkdir -p "$dest"

    run -0 env HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","havesudo":true,"testing":true,"shell":"zsh","chezmoi":{"os":"darwin"}}' \
        apply --dry-run --force --no-pager

    run -0 env HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"macbook-pro-m4","owner":"personal","havesudo":true,"testing":true,"shell":"zsh","chezmoi":{"os":"darwin"}}' \
        apply --dry-run --force --no-pager

    run -0 env HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"raven","owner":"mpcdf","havesudo":false,"testing":true,"shell":"bash","chezmoi":{"os":"linux"}}' \
        apply --dry-run --force --no-pager
}

@test "rendered ssh config is valid for ssh -G (guards UseKeychain and cluster hosts by platform/owner)" {
    local cfg="$BATS_TEST_TMPDIR/ssh_config"
    local mac_cfg="$BATS_TEST_TMPDIR/ssh_config_mac"
    local linux_cfg="$BATS_TEST_TMPDIR/ssh_config_linux"

    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$cfg"
    run -0 ssh -G -F "$cfg" github.com
    grep -iq 'ignoreunknown usekeychain' <<< "$output"

    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"macbook-pro-m4","owner":"personal","chezmoi":{"os":"darwin"}}' \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$mac_cfg"
    grep -q 'UseKeychain yes' "$mac_cfg"
    grep -q 'colima/ssh_config' "$mac_cfg"
    grep -q 'mpcdf.mpg.de' "$mac_cfg"
    grep -q 'in.mpiib-berlin.mpg.de' "$mac_cfg"
    grep -q 'molgen.mpg.de' "$mac_cfg"
    if [ "$(uname -s)" = 'Darwin' ]; then
        run -0 ssh -G -F "$mac_cfg" logan-1
        grep -iq 'hostname logan-1.in.mpiib-berlin.mpg.de' <<< "$output"
    fi

    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"raven","owner":"mpcdf","chezmoi":{"os":"linux"}}' \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$linux_cfg"
    run ! grep -q 'UseKeychain yes' "$linux_cfg"
    run ! grep -q 'colima/ssh_config' "$linux_cfg"
    run ! grep -Eq 'mpcdf\.mpg\.de|mpiib-berlin\.mpg\.de|molgen\.mpg\.de' "$linux_cfg"
    run -0 ssh -G -F "$linux_cfg" github.com
    grep -iq 'ignoreunknown usekeychain' <<< "$output"
}

@test "mise bootstrap package fragments split macbook-air-m2 base packages from other-Mac extras" {
    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_02-install-system-packages.sh.tmpl"
    [[ "$output" == *'10-macos-packages.toml hash:'* ]]
    [[ "$output" != *'20-macos-extra-apps.toml hash:'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"macbook-pro-m4","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_02-install-system-packages.sh.tmpl"
    [[ "$output" == *'10-macos-packages.toml hash:'* ]]
    [[ "$output" == *'20-macos-extra-apps.toml hash:'* ]]

    grep -q '"brew-cask:visual-studio-code"' "$ROOT/home/dot_config/mise/conf.d/20-macos-extra-apps.toml"
    grep -q '"brew:r"' "$ROOT/home/dot_config/mise/conf.d/20-macos-extra-apps.toml"
    run ! grep -q '"brew-cask:visual-studio-code"' "$ROOT/home/dot_config/mise/conf.d/10-macos-packages.toml"
}

@test "global mise config gates go-backend tools to darwin and keeps quarto-cli cross-platform" {
    local tmpl="$BATS_TEST_TMPDIR/check-mise.tmpl"
    cat > "$tmpl" <<'EOF'
{{- $cfg := include "dot_config/mise/config.toml" | fromToml -}}
{{- $go := index $cfg.tools "go" -}}
{{- $go_os := index $go "os" | toJson -}}
go={{ $go_os }}
{{- range $k, $v := $cfg.tools -}}
  {{- if hasPrefix "go:" $k -}}
    {{- $tool_os := "unrestricted" -}}
    {{- if kindIs "map" $v -}}
      {{- $tool_os = (get $v "os" | default "unrestricted") | toJson -}}
    {{- end }}
{{ $k }}={{ $tool_os }}
  {{- end -}}
{{- end -}}
{{- $quarto := index $cfg.tools "github:quarto-dev/quarto-cli" }}
quarto_platforms={{ index $quarto "platforms" | keys | sortAlpha | toJson }}
EOF

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        execute-template --file -- "$tmpl"
    [[ "$output" == *'go=["darwin"]'* ]]
    [[ "$output" == *'go:github.com/t-silvers/plumb/cmd/plumb=["darwin"]'* ]]
    [[ "$output" != *'=unrestricted'* ]]
    [[ "$output" == *'quarto_platforms=["linux-arm64","linux-x64","macos-arm64","macos-x64"]'* ]]
}

@test "macOS zsh login and interactive shells start cleanly under set -u without optional tools" {
    local zdot="$BATS_TEST_TMPDIR/zdot"
    local fake_home="$BATS_TEST_TMPDIR/home"
    mkdir -p "$zdot" "$fake_home"
    for f in zshenv zprofile zshrc; do
        chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
            --override-data '{"hostname":"macbook-air-m2","havesudo":true,"shell":"zsh","chezmoi":{"os":"darwin"}}' \
            execute-template --file -- "$ROOT/home/dot_${f}.tmpl" > "$zdot/.$f"
    done
    run ! grep -Eq 'brew (shellenv|--prefix)' "$zdot/.zprofile" "$zdot/.zshrc"

    # shellcheck disable=SC2016
    run -0 --separate-stderr env -u EDITOR -u VSCODE_INJECTION HOME="$fake_home" ZDOTDIR="$zdot" \
        PATH=/usr/bin:/bin zsh -u -d -l -c 'printf "%s\n" "$EDITOR"'
    [ "$output" = 'vi' ]
    [ -z "$stderr" ]

    run -0 --separate-stderr env HOME="$fake_home" ZDOTDIR="$zdot" PATH=/usr/bin:/bin \
        zsh -d -i -c 'exit 0'
    [ -z "$output" ]
    [ -z "$stderr" ]
}

@test "Linux cluster bash sets /ptmp cache default and omits macOS paths" {
    local profile="$BATS_TEST_TMPDIR/profile"
    local rc="$BATS_TEST_TMPDIR/rc"
    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        execute-template '{{ template "startup/profile" (merge (dict "shell" "bash" "os" "linux" "hostname" "raven") .tools) }}' \
        > "$profile"
    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        execute-template '{{ template "startup/rc" (merge (dict "shell" "bash" "os" "linux" "hostname" "raven") .tools) }}' \
        > "$rc"

    # shellcheck disable=SC2016
    run -0 env -u XDG_CACHE_HOME bash --noprofile --norc -c 'source "$1"; printf "%s\n" "$XDG_CACHE_HOME"' -- "$profile"
    [ "$output" = "/ptmp/$USER/.cache" ]
    run ! grep -Eq 'Visual Studio|lmstudio' "$profile"

    # shellcheck disable=SC2016
    run -0 --separate-stderr bash --noprofile --norc -c 'source "$1"' -- "$rc"
    [ -z "$output" ]
    [ -z "$stderr" ]
}
