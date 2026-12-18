#!/usr/bin/env bats

bats_require_minimum_version 1.11.0

setup_file() {
    export ROOT
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    export CHEZMOI_CFG="$BATS_FILE_TMPDIR/chezmoi.toml"
    SMOKE=1 chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$CHEZMOI_CFG"
}

@test "backup script copies managed files while excluding .netrc" {
    local fake_home="$BATS_TEST_TMPDIR/home"
    local cache="$BATS_TEST_TMPDIR/cache"
    local bin="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$fake_home" "$bin"
    printf 'machine secret\n' > "$fake_home/.netrc"
    printf 'export FOO=1\n' > "$fake_home/.zshenv"

    cat > "$bin/chezmoi" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    *managed*) printf '.netrc\n.zshenv\n' ;;
esac
EOF
    chmod +x "$bin/chezmoi"

    run -0 env HOME="$fake_home" XDG_CACHE_HOME="$cache" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" \
        CHEZMOI_EXECUTABLE="$bin/chezmoi" CHEZMOI_CONFIG_FILE="$CHEZMOI_CFG" \
        bash "$ROOT/home/.chezmoiscripts/run_before_01-backup-dotfiles.sh"

    local snap
    snap="$(find "$cache/snapshots/dotfiles" -mindepth 2 -maxdepth 2 -type d | head -n 1)"
    [ -f "$snap/.zshenv" ]
    [ ! -e "$snap/.netrc" ]
}

@test "delete-snapshot.sh rejects traversal, bad formats, and escaping symlinks" {
    local snaps="$BATS_TEST_TMPDIR/snaps"
    local escape="$BATS_TEST_TMPDIR/escape"
    mkdir -p "$snaps/2026-11-01/12-00-00" "$escape"
    ln -s "$escape" "$snaps/2026-11-01/12-00-01"

    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '../escape'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/../../escape'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" 'not-a-date'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/12-00-01'
    [ -d "$escape" ]

    run -0 bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/12-00-00'
    [ ! -e "$snaps/2026-11-01/12-00-00" ]
}

@test "setup-keychain.sh reads secrets on stdin without passing passwords in argv" {
    if [ "$(uname -s)" != 'Darwin' ]; then
        skip 'setup-keychain.sh only invokes security on Darwin'
    fi
    local bin="$BATS_TEST_TMPDIR/bin"
    local calls="$BATS_TEST_TMPDIR/calls"
    mkdir -p "$bin"
    cat > "$bin/security" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$calls"
if [ "\$1" = add-generic-password ]; then
    for arg in "\$@"; do
        [[ "\$arg" != *'super-secret'* ]] || exit 99
    done
    exit 0
fi
exit 44
EOF
    chmod +x "$bin/security"

    run -0 bats_pipe printf 'super-secret\n' \| env SMOKE=0 CHEZMOI_SOURCE_DIR="$ROOT/home" \
        PATH="$bin:$PATH" bash "$ROOT/setup-keychain.sh" user:svc
    run ! grep -q 'super-secret' "$calls"
}

@test "mise install script does not leak GitHub tokens to stdout or stderr" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local fake_home="$BATS_TEST_TMPDIR/home"
    local script="$BATS_TEST_TMPDIR/install-mise.sh"
    mkdir -p "$bin" "$fake_home/.config/mise"
    : > "$fake_home/.config/mise/config.toml"

    cat > "$bin/mise" <<'EOF'
#!/usr/bin/env bash
if [ "$1 $2" = 'token github' ]; then printf 'ghp_secret_token\n'; fi
EOF
    chmod +x "$bin/mise"

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data "{\"tools\":{\"mise\":\"$bin/mise\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_06-install-mise-tools.sh.tmpl" \
        > "$script"

    run -0 env HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
    [[ "$output" != *'ghp_secret_token'* ]]
}

@test "vscode extension script installs only missing extensions case-insensitively" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local calls="$BATS_TEST_TMPDIR/calls"
    local script="$BATS_TEST_TMPDIR/install-vscode.sh"
    mkdir -p "$bin"

    cat > "$bin/code" <<EOF
#!/usr/bin/env bash
if [ "\$1" = '--list-extensions' ]; then
    printf 'Bierner.Markdown-Footnotes\n'
    exit 0
fi
printf '%s\n' "\$*" >> "$calls"
EOF
    chmod +x "$bin/code"

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data "{\"tools\":{\"code\":\"$bin/code\"},\"vscode\":{\"extensions\":[\"bierner.markdown-footnotes\",\"tamasfe.even-better-toml\"]}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_07-install-vscode-extensions.sh.tmpl" \
        > "$script"

    run -0 env CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
    [ -f "$calls" ]
    [ "$(cat "$calls")" = "--install-extension tamasfe.even-better-toml" ]
}
