#!/usr/bin/env bats

bats_require_minimum_version 1.11.0

chezmoi_init_isolated() {
    SMOKE=1 chezmoi \
        --source "$ROOT" \
        --config "$CHEZMOI_INIT_CFG" \
        --cache "$CHEZMOI_CACHE" \
        --persistent-state "$CHEZMOI_STATE" \
        --destination "$CHEZMOI_DEST" \
        --refresh-externals=never \
        "$@"
}

chezmoi_isolated() {
    SMOKE=1 chezmoi \
        --source "$ROOT" \
        --config "$CHEZMOI_CFG" \
        --cache "$CHEZMOI_CACHE" \
        --persistent-state "$CHEZMOI_STATE" \
        --destination "$CHEZMOI_DEST" \
        --refresh-externals=never \
        "$@"
}

setup_file() {
    export ROOT
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    export CHEZMOI_INIT_CFG="$BATS_FILE_TMPDIR/init-chezmoi.toml"
    export CHEZMOI_CFG="$BATS_FILE_TMPDIR/chezmoi.toml"
    export CHEZMOI_CACHE="$BATS_FILE_TMPDIR/chezmoi-cache"
    export CHEZMOI_STATE="$BATS_FILE_TMPDIR/chezmoistate.boltdb"
    export CHEZMOI_DEST="$BATS_FILE_TMPDIR/home"
    mkdir -p "$CHEZMOI_DEST"
    : > "$CHEZMOI_INIT_CFG"
    chezmoi_init_isolated execute-template --init \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$CHEZMOI_CFG"
}

setup() {
    CHEZMOI_CACHE="$BATS_TEST_TMPDIR/chezmoi-cache"
    CHEZMOI_STATE="$BATS_TEST_TMPDIR/chezmoistate.boltdb"
    CHEZMOI_DEST="$BATS_TEST_TMPDIR/home"
    mkdir -p "$CHEZMOI_DEST"
}

@test "backup script copies managed files while excluding .netrc" {
    local fake_home="$CHEZMOI_DEST"
    local cache="$BATS_TEST_TMPDIR/cache"
    local bin="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$fake_home/dir with spaces" "$fake_home/nested" "$bin"
    printf 'machine secret\n' > "$fake_home/.netrc"
    printf 'another secret\n' > "$fake_home/nested/.netrc"
    printf 'spaced secret\n' > "$fake_home/dir with spaces/.netrc"
    printf 'export FOO=1\n' > "$fake_home/.zshenv"
    printf 'ordinary file\n' > "$fake_home/dir with spaces/.netrc.bak"

    cat > "$bin/chezmoi" <<'EOF'
#!/usr/bin/env bash
[ "$SMOKE" = 1 ] || exit 2
src="" cfg="" refresh=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --source) src="${2:-}"; shift 2 ;;
        --config) cfg="${2:-}"; shift 2 ;;
        --refresh-externals=never) refresh=1; shift ;;
        managed) break ;;
        *) exit 2 ;;
    esac
done
[ "$src" = "$CHEZMOI_SOURCE_DIR" ] && [ "$cfg" = "$CHEZMOI_CONFIG_FILE" ] && [ "$refresh" -eq 1 ] || exit 2
[ "$#" -eq 3 ] && [ "$1" = managed ] && [ "$2" = -i ] && [ "$3" = files ] || exit 2
printf '%s\n' .netrc .zshenv '' nested/.netrc 'dir with spaces/.netrc' 'dir with spaces/.netrc.bak' missing
EOF
    chmod +x "$bin/chezmoi"

    run -0 env HOME="$fake_home" XDG_CACHE_HOME="$cache" \
        CHEZMOI_DEST_DIR="$fake_home" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" \
        CHEZMOI_EXECUTABLE="$bin/chezmoi" CHEZMOI_CONFIG_FILE="$CHEZMOI_CFG" \
        bash "$ROOT/home/.chezmoiscripts/run_before_01-backup-dotfiles.sh"

    [[ "$output" == *"File missing is managed by chezmoi, but does not exist"* ]]
    local snap
    snap="$(find "$cache/snapshots/dotfiles" -mindepth 2 -maxdepth 2 -type d | head -n 1)"
    [ -f "$snap/.zshenv" ]
    [ ! -e "$snap/.netrc" ]
    [ ! -e "$snap/nested/.netrc" ]
    [ ! -e "$snap/dir with spaces/.netrc" ]
    [ ! -e "$snap/missing" ]
    cmp "$fake_home/dir with spaces/.netrc.bak" "$snap/dir with spaces/.netrc.bak"

    local expected=$'.zshenv\ndir with spaces/.netrc.bak\nmissing'
    if [ -f /etc/krb5.conf ]; then
        expected+=$'\n/etc/krb5.conf'
    fi
    [ "$(cat "$snap/managed.txt")" = "$expected" ]
}

@test "backup stops before writing a manifest if enumeration fails" {
    local cache="$BATS_TEST_TMPDIR/cache"
    local mock="$BATS_TEST_TMPDIR/chezmoi"
    cat > "$mock" <<'EOF'
#!/usr/bin/env bash
echo .zshenv
exit 42
EOF
    chmod +x "$mock"
    run -42 env -u CHEZMOI_CONFIG_FILE HOME="$CHEZMOI_DEST" CHEZMOI_DEST_DIR="$CHEZMOI_DEST" \
        XDG_CACHE_HOME="$cache" CHEZMOI_SOURCE_DIR="$ROOT/home" CHEZMOI_EXECUTABLE="$mock" \
        bash "$ROOT/home/.chezmoiscripts/run_before_01-backup-dotfiles.sh"
    [ -z "$(find "$cache" -name managed.txt)" ]
}

@test "delete-snapshot.sh rejects traversal, bad formats, and escaping symlinks" {
    local snaps="$BATS_TEST_TMPDIR/snaps [1]"
    local escape="$snaps-other"
    mkdir -p "$snaps/2026-11-01/12-00-00" "$escape"
    ln -s "$escape" "$snaps/2026-11-01/12-00-01"
    ln -s "$snaps" "$snaps/2026-11-01/12-00-02"
    touch "$snaps/2026-11-01/12-00-03"

    run -0 bash "$ROOT/.github/scripts/delete-snapshot.sh" --check "$snaps" '2026-11-01'
    run -0 bash "$ROOT/.github/scripts/delete-snapshot.sh" --check "$snaps" '2026-11-01/12-00-00'
    [ -d "$snaps/2026-11-01/12-00-00" ]
    run -1 bash "$ROOT/.github/scripts/delete-snapshot.sh" --check "$snaps" '2026-11-01/12-00-02'
    run -1 bash "$ROOT/.github/scripts/delete-snapshot.sh" --check "$snaps" '2026-11-01/12-00-03'
    run -1 bash "$ROOT/.github/scripts/delete-snapshot.sh" --check "$snaps" '2026-11-02'
    run -1 bash "$ROOT/.github/scripts/delete-snapshot.sh" --check / '2026-11-01'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '../escape'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/../../escape'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" 'not-a-date'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/12-00-01'
    [ -d "$escape" ]

    run -0 bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/12-00-00'
    [ ! -e "$snaps/2026-11-01/12-00-00" ]
}

mock_keychain() {
    local bin="$BATS_TEST_TMPDIR/bin"
    export CALLS="$BATS_TEST_TMPDIR/calls" CHEZMOI_SOURCE_DIR="$ROOT/home" SMOKE=0
    mkdir -p "$bin"
    cat > "$bin/uname" <<'EOF'
#!/usr/bin/env bash
echo "${MOCK_OS:-Darwin}"
EOF
    cat > "$bin/security" <<'EOF'
#!/usr/bin/env bash
printf '[%s]' "$@" >> "$CALLS"
printf '\n' >> "$CALLS"
if [ "$1" = find-generic-password ] && [ "$3" = existing ]; then
    exit 0
fi
if [ "$1" = add-generic-password ]; then
    for arg in "$@"; do
        [[ "$arg" != *'super-secret'* ]] || exit 99
    done
    grep -Fxq 'super-secret' || exit 98
    exit 0
fi
exit 44
EOF
    chmod +x "$bin/uname" "$bin/security"
    export PATH="$bin:$PATH"
}

@test "setup-keychain.sh reads secrets on stdin without passing passwords in argv" {
    mock_keychain
    run -0 bats_pipe printf 'super-secret\n' \| bash "$ROOT/setup-keychain.sh" user:svc
    run ! grep -q 'super-secret' "$CALLS"
    grep -Fxq '[add-generic-password][-a][user][-s][svc][-w]' "$CALLS"
}

@test "setup-keychain.sh keeps existing accounts and splits on the first colon" {
    mock_keychain
    run -0 bash "$ROOT/setup-keychain.sh" 'existing:my service:host' existing::
    diff -u - "$CALLS" <<'EOF'
[find-generic-password][-a][existing][-s][my service:host]
[find-generic-password][-a][existing][-s][:]
EOF
}

@test "setup-keychain.sh checks smoke, argument count and platform before parsing pairs" {
    mock_keychain
    run -0 env SMOKE=1 bash "$ROOT/setup-keychain.sh"
    run -1 env MOCK_OS=Linux bash "$ROOT/setup-keychain.sh"
    run -0 env MOCK_OS=Linux bash "$ROOT/setup-keychain.sh" invalid
    for pair in '' invalid :service user:; do
        run -1 bash "$ROOT/setup-keychain.sh" "$pair"
        [[ "$output" == *'usage: setup-keychain.sh'* ]]
    done
    [ ! -e "$CALLS" ]
}

@test "mise install script does not leak GitHub tokens to stdout or stderr" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local fake_home="$CHEZMOI_DEST"
    local script="$BATS_TEST_TMPDIR/install-mise.sh"
    mkdir -p "$bin" "$fake_home/.config/mise"
    : > "$fake_home/.config/mise/config.toml"

    cat > "$bin/mise" <<'EOF'
#!/usr/bin/env bash
if [ "$1 $2" = 'token github' ]; then printf 'ghp_secret_token\n'; fi
EOF
    chmod +x "$bin/mise"

    chezmoi_isolated \
        --override-data "{\"tools\":{\"mise\":\"$bin/mise\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_06-install-mise-tools.sh.tmpl" \
        > "$script"

    run -0 env HOME="$fake_home" XDG_CONFIG_HOME="$fake_home/.config" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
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

    chezmoi_isolated \
        --override-data "{\"tools\":{\"code\":\"$bin/code\"},\"vscode\":{\"extensions\":[\"bierner.markdown-footnotes\",\"tamasfe.even-better-toml\"]}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_07-install-vscode-extensions.sh.tmpl" \
        > "$script"

    run -0 env HOME="$CHEZMOI_DEST" CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
    [ -f "$calls" ]
    [ "$(cat "$calls")" = "--install-extension tamasfe.even-better-toml" ]
}

@test "lint-shell.sh and check-dry-run.sh ignore poisoned HOME, ~/.config/chezmoi, and OS Keychain" {
    local poison="$BATS_TEST_TMPDIR/poison"
    local bin="$BATS_TEST_TMPDIR/bin"
    local security_calls="$BATS_TEST_TMPDIR/security_calls"
    mkdir -p "$poison/.config/chezmoi" "$poison/.cache" "$poison/.config/colima" "$bin"

    printf 'THIS IS INVALID TOML {{{{\n' > "$poison/.config/chezmoi/chezmoi.toml"
    printf 'not-a-valid-boltdb\n' > "$poison/.config/chezmoi/chezmoistate.boltdb"
    printf 'not-a-directory\n' > "$poison/.cache/chezmoi"
    printf 'enable=all\n' > "$poison/.shellcheckrc"
    printf 'enable=all\n' > "$poison/.config/shellcheckrc"
    printf 'InvalidDirectiveXYZ yes\n' > "$poison/.config/colima/ssh_config"

    cat > "$bin/security" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$security_calls"
exit 99
EOF
    chmod +x "$bin/security"

    local mise_data="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}"
    local mise_cfg="${MISE_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/mise}"
    local mise_cache="${MISE_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/mise}"

    run -0 env -u SMOKE \
        HOME="$poison" \
        XDG_CONFIG_HOME="$poison/.config" \
        XDG_CACHE_HOME="$poison/.cache" \
        CHEZMOI_CONFIG_FILE="$poison/.config/chezmoi/chezmoi.toml" \
        CHEZMOI_CACHE_DIR="$poison/.cache/chezmoi" \
        CHEZMOI_PERSISTENT_STATE="$poison/.config/chezmoi/chezmoistate.boltdb" \
        CHEZMOI_DEST_DIR="$poison" \
        MISE_DATA_DIR="$mise_data" \
        MISE_CONFIG_DIR="$mise_cfg" \
        MISE_CACHE_DIR="$mise_cache" \
        PATH="$bin:$PATH" \
        bash "$ROOT/.github/scripts/lint-shell.sh" "$ROOT"
    [ ! -e "$security_calls" ]

    run -0 env -u SMOKE \
        HOME="$poison" \
        XDG_CONFIG_HOME="$poison/.config" \
        XDG_CACHE_HOME="$poison/.cache" \
        CHEZMOI_CONFIG_FILE="$poison/.config/chezmoi/chezmoi.toml" \
        CHEZMOI_CACHE_DIR="$poison/.cache/chezmoi" \
        CHEZMOI_PERSISTENT_STATE="$poison/.config/chezmoi/chezmoistate.boltdb" \
        CHEZMOI_DEST_DIR="$poison" \
        MISE_DATA_DIR="$mise_data" \
        MISE_CONFIG_DIR="$mise_cfg" \
        MISE_CACHE_DIR="$mise_cache" \
        PATH="$bin:$PATH" \
        bash "$ROOT/.github/scripts/check-dry-run.sh" "$ROOT"
    [ ! -e "$security_calls" ]
    [ ! -e "$poison/.zshrc" ]
    [ ! -e "$poison/.bashrc" ]
}
