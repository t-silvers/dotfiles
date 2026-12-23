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

@test "mise per-tool postinstall hooks fire on install with rendered XDG env" {
    local work="$BATS_TEST_TMPDIR/work"
    local plugin="$BATS_TEST_TMPDIR/plugin"
    local cfg_dir="$BATS_TEST_TMPDIR/mise-cfg"
    local data_dir="$BATS_TEST_TMPDIR/mise-data"
    local cache_dir="$BATS_TEST_TMPDIR/mise-cache"
    local state_dir="$BATS_TEST_TMPDIR/mise-state"
    local fake_home="$BATS_TEST_TMPDIR/fake-home"
    local xdg_data="$BATS_TEST_TMPDIR/xdg-data"
    local xdg_cache="$BATS_TEST_TMPDIR/xdg-cache"
    local calls="$BATS_TEST_TMPDIR/hook-calls"
    local tmpl="$BATS_TEST_TMPDIR/extract-postinstall.tmpl"

    mkdir -p "$work" "$plugin/bin" "$cfg_dir" "$data_dir" "$cache_dir" "$state_dir" "$fake_home/.config/mise/hooks"

    cat > "$plugin/bin/list-all" <<'EOF'
#!/usr/bin/env bash
echo "1.0.0"
EOF
    cat > "$plugin/bin/install" <<'EOF'
#!/usr/bin/env bash
mkdir -p "$ASDF_INSTALL_PATH/bin"
printf '#!/usr/bin/env bash\necho ok\n' > "$ASDF_INSTALL_PATH/bin/dummy"
chmod +x "$ASDF_INSTALL_PATH/bin/dummy"
EOF
    chmod +x "$plugin/bin/list-all" "$plugin/bin/install"

    for hook in sync-opengrep-rules.sh sync-osv-db.sh; do
        cat > "$fake_home/.config/mise/hooks/$hook" <<EOF
#!/usr/bin/env bash
printf '%s|og=%s|osv=%s\n' "$hook" "\${OPENGREP_RULES:-}" "\${OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY:-}" >> "$calls"
EOF
        chmod +x "$fake_home/.config/mise/hooks/$hook"
    done

    cat > "$tmpl" <<'EOF'
{{- $cfg := include "dot_config/mise/config.toml" | fromToml -}}
{{- $og := index $cfg.tools "opengrep" -}}
{{- $osv := index $cfg.tools "osv-scanner" -}}
[tools]
dummy-og = { version = "1.0.0", postinstall = {{ index $og "postinstall" | toJson }} }
dummy-osv = { version = "1.0.0", postinstall = {{ index $osv "postinstall" | toJson }} }

[env]
OPENGREP_RULES = {{ index $cfg.env "OPENGREP_RULES" | toJson }}
OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY = {{ index $cfg.env "OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY" | toJson }}
EOF
    chezmoi_isolated execute-template --file -- "$tmpl" > "$cfg_dir/config.toml"

    run -0 env -u MISE_ENV -u MISE_OVERRIDE_CONFIG_FILENAMES -u OPENGREP_RULES -u OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY \
        HOME="$fake_home" \
        XDG_CONFIG_HOME="$fake_home/.config" \
        XDG_DATA_HOME="$xdg_data" \
        XDG_CACHE_HOME="$xdg_cache" \
        MISE_CONFIG_DIR="$cfg_dir" \
        MISE_DATA_DIR="$data_dir" \
        MISE_CACHE_DIR="$cache_dir" \
        MISE_STATE_DIR="$state_dir" \
        MISE_CEILING_PATHS="$BATS_TEST_TMPDIR" \
        MISE_GLOBAL_CONFIG_FILE="$cfg_dir/config.toml" \
        bash -c '
            set -euo pipefail
            cd "$1"
            mise trust "$MISE_CONFIG_DIR/config.toml"
            mise plugin link dummy-og "$2"
            mise plugin link dummy-osv "$2"
            mise install dummy-og dummy-osv
        ' -- "$work" "$plugin"

    grep -Fxq "sync-opengrep-rules.sh|og=$xdg_data/opengrep-rules|osv=$xdg_cache/osv-scanner" "$calls"
    grep -Fxq "sync-osv-db.sh|og=$xdg_data/opengrep-rules|osv=$xdg_cache/osv-scanner" "$calls"
}

@test "sync-osv-db.sh downloads OSV archives, refreshes conditionally, and preserves DB on failure" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local cache_root="$BATS_TEST_TMPDIR/osv-cache"
    local calls="$BATS_TEST_TMPDIR/curl-calls"
    mkdir -p "$bin"

    cat > "$bin/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$CURL_CALLS"
out="" cond=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -z) cond="$2"; shift 2 ;;
        *) shift ;;
    esac
done
if [ "${CURL_FAIL:-0}" = 1 ]; then
    printf 'partial-corrupt' > "$out"
    exit 22
fi
if [ -n "$cond" ]; then
    # Simulate HTTP 304 Not Modified: leave output file empty
    exit 0
fi
printf 'PK\005\006fixture-zip\n' > "$out"
EOF
    chmod +x "$bin/curl"

    # Initial sync fetches all 4 default ecosystems into osv-scalibr/<eco>/all.zip
    run -0 env PATH="$bin:$PATH" CURL_CALLS="$calls" OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY="$cache_root" \
        bash "$ROOT/home/dot_config/mise/hooks/executable_sync-osv-db.sh"
    for eco in PyPI crates.io Go npm; do
        [ -s "$cache_root/osv-scalibr/$eco/all.zip" ]
        grep -Fq "https://osv-vulnerabilities.storage.googleapis.com/$eco/all.zip" "$calls"
    done
    [ -z "$(find "$cache_root" -name '.all.zip.*')" ]

    # Re-run uses -z <dest> conditional check and keeps existing DB intact on HTTP 304
    : > "$calls"
    run -0 env PATH="$bin:$PATH" CURL_CALLS="$calls" OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY="$cache_root" \
        OSV_OFFLINE_ECOSYSTEMS="PyPI" \
        bash "$ROOT/home/dot_config/mise/hooks/executable_sync-osv-db.sh"
    grep -Fq -- "-z $cache_root/osv-scalibr/PyPI/all.zip" "$calls"
    grep -Fq 'fixture-zip' "$cache_root/osv-scalibr/PyPI/all.zip"
    [ -z "$(find "$cache_root" -name '.all.zip.*')" ]

    # Failed download exits non-zero, removes partial temp file, and preserves prior DB
    run -22 env PATH="$bin:$PATH" CURL_CALLS="$calls" CURL_FAIL=1 \
        OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY="$cache_root" \
        OSV_OFFLINE_ECOSYSTEMS="PyPI" \
        bash "$ROOT/home/dot_config/mise/hooks/executable_sync-osv-db.sh"
    grep -Fq 'fixture-zip' "$cache_root/osv-scalibr/PyPI/all.zip"
    [ -z "$(find "$cache_root" -name '.all.zip.*')" ]
}

@test "sync-opengrep-rules.sh fetches curated rule packs, strips non-rule files, and updates incrementally" {
    local tob="$BATS_TEST_TMPDIR/tob-repo"
    local og="$BATS_TEST_TMPDIR/og-repo"
    local xdg_data="$BATS_TEST_TMPDIR/data"
    local xdg_cache="$BATS_TEST_TMPDIR/cache"

    make_rule_repo() {
        local dir="$1"
        mkdir -p "$dir/python" "$dir/apex"
        git -C "$dir" init -q -b main
        git -C "$dir" config user.email test@example.com
        git -C "$dir" config user.name Test
        git -C "$dir" config uploadpack.allowFilter true
        printf 'repos: []\n' > "$dir/.pre-commit-config.yaml"
        printf 'rules:\n  - id: v1-rule\n' > "$dir/python/ok.yaml"
        printf 'rules:\n  - id: drop-me\n' > "$dir/python/old.yml"
        printf 'print("fixture")\n' > "$dir/python/ok.py"
        printf 'rules:\n  - id: excluded-lang\n' > "$dir/apex/excluded.yaml"
        git -C "$dir" add .
        git -C "$dir" commit -q -m init
    }
    make_rule_repo "$tob"
    make_rule_repo "$og"

    run_sync() {
        env -u OPENGREP_RULES_DIR \
            XDG_DATA_HOME="$xdg_data" \
            XDG_CACHE_HOME="$xdg_cache" \
            GIT_CONFIG_COUNT=2 \
            GIT_CONFIG_KEY_0="url.file://$tob.insteadOf" \
            GIT_CONFIG_VALUE_0="https://github.com/trailofbits/semgrep-rules.git" \
            GIT_CONFIG_KEY_1="url.file://$og.insteadOf" \
            GIT_CONFIG_VALUE_1="https://github.com/opengrep/opengrep-rules.git" \
            bash "$ROOT/home/dot_config/mise/hooks/executable_sync-opengrep-rules.sh"
    }

    run -0 run_sync
    for pack in trailofbits opengrep-rules; do
        [ -f "$xdg_data/opengrep-rules/$pack/python/ok.yaml" ]
        [ -f "$xdg_data/opengrep-rules/$pack/python/old.yml" ]
        [ ! -e "$xdg_data/opengrep-rules/$pack/.pre-commit-config.yaml" ]
        [ ! -e "$xdg_data/opengrep-rules/$pack/python/ok.py" ]
        [ ! -e "$xdg_data/opengrep-rules/$pack/apex" ]
        [ ! -e "$xdg_data/opengrep-rules/$pack/.git" ]
    done

    # Upstream update adds a rule and removes an old rule; re-sync replaces packs cleanly
    printf 'rules:\n  - id: v2-rule\n' > "$tob/python/ok.yaml"
    rm "$tob/python/old.yml"
    git -C "$tob" add -A
    git -C "$tob" commit -q -m update

    run -0 run_sync
    grep -Fq 'v2-rule' "$xdg_data/opengrep-rules/trailofbits/python/ok.yaml"
    [ ! -e "$xdg_data/opengrep-rules/trailofbits/python/old.yml" ]
    [ -z "$(find "$xdg_data/opengrep-rules" -maxdepth 1 \( -name '.staging.*' -o -name '.prev-*' \))" ]
}
