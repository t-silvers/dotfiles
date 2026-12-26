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
refresh=0 saw_managed=0
for arg in "$@"; do
    case "$arg" in
        --refresh-externals=never) refresh=1 ;;
        managed) saw_managed=1 ;;
    esac
done
[ "$refresh" -eq 1 ] && [ "$saw_managed" -eq 1 ] || exit 2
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

@test "setup-keychain.sh reads secrets on stdin, skips existing accounts, and splits on first colon" {
    mock_keychain
    run -0 bats_pipe printf 'super-secret\n' \| \
        bash "$ROOT/setup-keychain.sh" user:svc 'existing:my service:host' existing::
    run ! grep -q 'super-secret' "$CALLS"
    diff -u - "$CALLS" <<'EOF'
[find-generic-password][-a][user][-s][svc]
[add-generic-password][-a][user][-s][svc][-w]
[find-generic-password][-a][existing][-s][my service:host]
[find-generic-password][-a][existing][-s][:]
EOF
}

@test "setup-keychain.sh no-ops on SMOKE or non-Darwin and rejects malformed pairs" {
    mock_keychain
    run -0 env SMOKE=1 bash "$ROOT/setup-keychain.sh"
    run -0 env MOCK_OS=Linux bash "$ROOT/setup-keychain.sh" user:svc
    for pair in '' invalid :service user:; do
        run -1 bash "$ROOT/setup-keychain.sh" "$pair"
        [[ "$output" == *'usage: setup-keychain.sh'* ]]
    done
    [ ! -e "$CALLS" ]
}

@test "mise install script hides GitHub tokens and falls back to gh auth login" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local calls="$BATS_TEST_TMPDIR/calls"
    local fake_home="$CHEZMOI_DEST"
    local script="$BATS_TEST_TMPDIR/install-mise.sh"
    mkdir -p "$bin" "$fake_home/.config/mise"
    : > "$fake_home/.config/mise/config.toml"

    cat > "$bin/mise" <<EOF
#!/usr/bin/env bash
printf 'mise:%s\n' "\$*" >> "$calls"
if [ "\$1 \$2" = 'token github' ]; then
    if [ "\${MISE_HAS_TOKEN:-1}" = 1 ]; then
        printf 'ghp_secret_token\n'
        printf 'ghp_secret_token\n' >&2
        exit 0
    fi
    exit 1
fi
EOF
    cat > "$bin/gh" <<EOF
#!/usr/bin/env bash
printf 'gh:%s\n' "\$*" >> "$calls"
EOF
    chmod +x "$bin/mise" "$bin/gh"

    chezmoi_isolated \
        --override-data "{\"tools\":{\"mise\":\"$bin/mise\",\"gh\":\"$bin/gh\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_06-install-mise-tools.sh.tmpl" \
        > "$script"

    run -0 env HOME="$fake_home" XDG_CONFIG_HOME="$fake_home/.config" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" MISE_HAS_TOKEN=1 bash "$script"
    [[ "$output" != *'ghp_secret_token'* ]]
    run ! grep -q '^gh:' "$calls"
    grep -Fxq "mise:trust $fake_home/.config/mise/config.toml" "$calls"
    grep -Fxq 'mise:install' "$calls"
    grep -Fxq 'mise:prune -y' "$calls"

    : > "$calls"
    run -0 env HOME="$fake_home" XDG_CONFIG_HOME="$fake_home/.config" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" MISE_HAS_TOKEN=0 bash "$script"
    grep -Fq 'gh:auth login -p ssh -h github.com --insecure-storage --skip-ssh-key -w' "$calls"
    grep -Fxq 'mise:install' "$calls"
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

@test "github auth script skips existing signing keys, handles gh upload errors, and cleans up only its own agent" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local calls="$BATS_TEST_TMPDIR/calls"
    local fake_home="$CHEZMOI_DEST"
    local script="$BATS_TEST_TMPDIR/github-auth.sh"
    local key_path="$fake_home/.ssh/id_ed25519_github"
    local key_body='test-ed25519-key-body'
    mkdir -p "$bin" "$fake_home/.ssh"

    cat > "$bin/ssh-keygen" <<EOF
#!/usr/bin/env bash
out=""
while [ "\$#" -gt 0 ]; do
    case "\$1" in
        -f) out="\$2"; shift 2 ;;
        *) shift ;;
    esac
done
printf 'PRIVATE\n' > "\$out"
printf 'ssh-ed25519 %s test@example.com\n' '$key_body' > "\$out.pub"
printf 'ssh-keygen\n' >> "$calls"
EOF
    cat > "$bin/ssh-agent" <<EOF
#!/usr/bin/env bash
printf 'ssh-agent:%s\n' "\$*" >> "$calls"
if [ "\$1" = '-s' ]; then
    printf 'SSH_AUTH_SOCK=/tmp/mock-agent.sock; export SSH_AUTH_SOCK; SSH_AGENT_PID=99999; export SSH_AGENT_PID;\n'
fi
EOF
    cat > "$bin/ssh-add" <<EOF
#!/usr/bin/env bash
printf 'ssh-add:%s\n' "\$*" >> "$calls"
EOF
    cat > "$bin/gh" <<EOF
#!/usr/bin/env bash
if [ "\$1 \$2" = 'ssh-key list' ]; then
    printf '%b' "\${GH_LIST_OUT:-}"
    exit 0
fi
printf 'gh:%s\n' "\$*" >> "$calls"
if [ -n "\${GH_ADD_OUT:-}" ]; then
    printf '%s\n' "\$GH_ADD_OUT" >&2
fi
exit "\${GH_ADD_EXIT:-0}"
EOF
    chmod +x "$bin/ssh-keygen" "$bin/ssh-agent" "$bin/ssh-add" "$bin/gh"

    chezmoi_isolated \
        --override-data "{\"tools\":{\"gh\":\"$bin/gh\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_once_after_03-setup-github-auth.sh.tmpl" \
        > "$script"

    # Missing identity + unset SSH_AUTH_SOCK: generates key, starts & cleans up its own agent, uploads signing key
    run -0 env -u SSH_AUTH_SOCK HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" \
        PATH="$bin:$PATH" GH_LIST_OUT="auth-key\tssh-ed25519 $key_body\t2026-01-01\tauthentication\n" \
        bash "$script"
    grep -Fxq 'ssh-keygen' "$calls"
    grep -Fxq 'ssh-agent:-s' "$calls"
    grep -Fxq "ssh-add:$key_path" "$calls"
    grep -Fxq 'ssh-agent:-k' "$calls"
    grep -Fxq "gh:ssh-key add $key_path.pub --type signing" "$calls"

    # Existing signing key with matching body skips upload and does not touch external SSH_AUTH_SOCK
    : > "$calls"
    run -0 env HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" SSH_AUTH_SOCK=/tmp/existing.sock \
        PATH="$bin:$PATH" GH_LIST_OUT="sign-key\tssh-ed25519 $key_body\t2026-01-01\tsigning\n" \
        bash "$script"
    [ ! -s "$calls" ]

    # Duplicate-key and missing-scope errors from gh ssh-key add exit 0; unexpected errors fail hard
    run -0 env HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" PATH="$bin:$PATH" \
        GH_LIST_OUT="" GH_ADD_EXIT=1 GH_ADD_OUT='key is already in use' bash "$script"
    run -0 env HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" PATH="$bin:$PATH" \
        GH_LIST_OUT="" GH_ADD_EXIT=1 GH_ADD_OUT='missing admin:ssh_signing_key scope' bash "$script"
    run -1 env HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" PATH="$bin:$PATH" \
        GH_LIST_OUT="" GH_ADD_EXIT=1 GH_ADD_OUT='HTTP 500 internal error' bash "$script"

    # Missing identity with pre-existing SSH_AUTH_SOCK reuses it and never kills ssh-agent
    rm -f "$key_path" "$key_path.pub"
    : > "$calls"
    run -0 env HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" SSH_AUTH_SOCK=/tmp/existing.sock \
        PATH="$bin:$PATH" GH_LIST_OUT="" bash "$script"
    grep -Fxq "ssh-add:$key_path" "$calls"
    run ! grep -q '^ssh-agent:' "$calls"
}

@test "rclone setup script deduplicates remotes, matches exact names, and preserves arg quoting" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local calls="$BATS_TEST_TMPDIR/calls"
    local script="$BATS_TEST_TMPDIR/rclone-setup.sh"
    mkdir -p "$bin"

    cat > "$bin/rclone" <<EOF
#!/usr/bin/env bash
if [ "\$1" = 'listremotes' ]; then
    printf 'foo_extra:\nbar:\n'
    exit 0
fi
printf '[%s]' "\$@" >> "$calls"
printf '\n' >> "$calls"
EOF
    chmod +x "$bin/rclone"

    chezmoi_isolated \
        --override-data "{\"tools\":{\"rclone\":\"$bin/rclone\"},\"rclone\":{\"listremotes\":[\"foo\",\"foo\",\"bar\"],\"remotes\":{\"foo\":{\"name\":\"foo\",\"type\":\"webdav\",\"args\":[\"url=https://example.com\",\"note=it's a test\"]},\"bar\":{\"name\":\"bar\",\"type\":\"drive\",\"args\":[]}}}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_05-setup-rclone-remotes.sh.tmpl" \
        > "$script"

    run -0 env HOME="$CHEZMOI_DEST" CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
    [ -f "$calls" ]
    [ "$(cat "$calls")" = "[config][create][foo][webdav][url=https://example.com][note=it's a test]" ]
}

@test "install.sh validates flags, checks GitHub user and CLT, and dispatches chezmoi init" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local calls="$BATS_TEST_TMPDIR/calls"
    mkdir -p "$bin"

    cat > "$bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${MOCK_HTTP_CODE:-200}"
EOF
    cat > "$bin/uname" <<'EOF'
#!/usr/bin/env bash
echo "${MOCK_OS:-Linux}"
EOF
    cat > "$bin/xcode-select" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = '-p' ]; then
    if [ "${MOCK_CLT:-1}" = 1 ]; then
        echo '/Library/Developer/CommandLineTools'
        exit 0
    fi
    exit 2
fi
exit 0
EOF
    cat > "$bin/chezmoi" <<EOF
#!/usr/bin/env bash
printf 'chezmoi:%s\n' "\$*" >> "$calls"
EOF
    cat > "$bin/fake-shell" <<EOF
#!/usr/bin/env bash
printf 'shell:%s\n' "\$*" >> "$calls"
EOF
    chmod +x "$bin/curl" "$bin/uname" "$bin/xcode-select" "$bin/chezmoi" "$bin/fake-shell"

    # Bad or missing CLI flags fail before network/chezmoi
    run -1 env HOME="$CHEZMOI_DEST" PATH="$bin:$PATH" SHELL="$bin/fake-shell" bash "$ROOT/install.sh"
    run -1 env HOME="$CHEZMOI_DEST" PATH="$bin:$PATH" SHELL="$bin/fake-shell" bash "$ROOT/install.sh" -x
    run -1 env HOME="$CHEZMOI_DEST" PATH="$bin:$PATH" SHELL="$bin/fake-shell" bash "$ROOT/install.sh" -g octocat extra

    # Non-200 GitHub user lookup aborts before running chezmoi
    run -1 env HOME="$CHEZMOI_DEST" PATH="$bin:$PATH" SHELL="$bin/fake-shell" MOCK_HTTP_CODE=404 \
        bash "$ROOT/install.sh" -g nonexistent

    # Missing Xcode CLT on Darwin aborts before running chezmoi
    run -1 env HOME="$CHEZMOI_DEST" PATH="$bin:$PATH" SHELL="$bin/fake-shell" MOCK_OS=Darwin MOCK_CLT=0 \
        bash "$ROOT/install.sh" -g octocat
    [ ! -e "$calls" ]

    # Default mode runs chezmoi init --apply and restarts login shell
    run -0 env HOME="$CHEZMOI_DEST" PATH="$bin:$PATH" SHELL="$bin/fake-shell" MOCK_OS=Darwin MOCK_CLT=1 \
        bash "$ROOT/install.sh" -g octocat
    diff -u - "$calls" <<'EOF'
chezmoi:init --apply octocat
shell:-l
EOF

    # -o switches to --one-shot
    : > "$calls"
    run -0 env HOME="$CHEZMOI_DEST" PATH="$bin:$PATH" SHELL="$bin/fake-shell" MOCK_OS=Linux \
        bash "$ROOT/install.sh" -g octocat -o
    diff -u - "$calls" <<'EOF'
chezmoi:init --one-shot octocat
shell:-l
EOF
}
