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

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"macbook-air-m2","chezmoi":{"os":"darwin"}}' managed
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.apm/apm.yml'* ]]
    [[ "$output" == *'.codex/hooks.json'* ]]
    [[ "$output" == *'.gemini/config/hooks.json'* ]]
    [[ "$output" != *'.gemini/config/skills.json'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"raven","havesudo":false,"shell":"bash","chezmoi":{"os":"linux"}}' managed
    [[ "$output" != *'.config/nono'* ]]
    [[ "$output" != *'.apm'* ]]
    [[ "$output" != *'.codex'* ]]
    [[ "$output" != *'.gemini'* ]]
    [[ "$output" != *'.config/homebrew'* ]]
    [[ "$output" != *'.netrc'* ]]
    [[ "$output" != *'Developer'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]
}

@test "chezmoi apply --dry-run succeeds offline for macOS and Linux cluster profiles" {
    local dest="$BATS_TEST_TMPDIR/home"
    mkdir -p "$dest"

    run -0 env HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"macbook-air-m2","havesudo":true,"testing":true,"shell":"zsh","chezmoi":{"os":"darwin"},"tools":{"brew":"/opt/homebrew/bin/brew"}}' \
        apply --dry-run --force --no-pager

    run -0 env HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"raven","havesudo":false,"testing":true,"shell":"bash","chezmoi":{"os":"linux"}}' \
        apply --dry-run --force --no-pager
}

@test "rendered ssh config is valid for ssh -G (guards UseKeychain on Linux)" {
    local cfg="$BATS_TEST_TMPDIR/ssh_config"
    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$cfg"
    run -0 ssh -G -F "$cfg" github.com
    grep -iq 'ignoreunknown usekeychain' <<< "$output"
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
        execute-template '{{ template "startup/profile" (merge (dict "shell" "bash" "os" "linux" "hostname" "raven" "brew" "") .tools) }}' \
        > "$profile"
    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        execute-template '{{ template "startup/rc" (merge (dict "shell" "bash" "os" "linux" "hostname" "raven" "brew" "") .tools) }}' \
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
