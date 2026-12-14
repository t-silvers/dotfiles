#!/usr/bin/env bats

bats_require_minimum_version 1.11.0

setup_file() {
    export ROOT
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    export CHEZMOI_CFG="$BATS_FILE_TMPDIR/chezmoi.toml"
    SMOKE=1 chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$CHEZMOI_CFG"
}

@test "backup script copies managed files while excluding .netrc and honors XDG cache rules" {
    local fake_home="$BATS_TEST_TMPDIR/home"
    local cache="$BATS_TEST_TMPDIR/cache"
    local bin="$BATS_TEST_TMPDIR/bin"
    local script="$BATS_TEST_TMPDIR/backup.sh"
    local raven_script="$BATS_TEST_TMPDIR/backup-raven.sh"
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

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"mac-studio-m5"}' \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_before_01-backup-dotfiles.sh.tmpl" \
        > "$script"

    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        HOME="$fake_home" XDG_CACHE_HOME="$cache" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" \
        CHEZMOI_EXECUTABLE="$bin/chezmoi" CHEZMOI_CONFIG_FILE="$CHEZMOI_CFG" \
        bash "$script"

    local snap
    snap="$(find "$cache/snapshots/dotfiles" -mindepth 2 -maxdepth 2 -type d | head -n 1)"
    [ -f "$snap/.zshenv" ]
    [ ! -e "$snap/.netrc" ]

    # Conflicting XDG_CONFIG_HOME fails pre-apply before creating any snapshot
    run ! env -u XDG_DATA_HOME -u XDG_STATE_HOME \
        XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/other-config" \
        HOME="$fake_home" XDG_CACHE_HOME="$cache" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" \
        CHEZMOI_EXECUTABLE="$bin/chezmoi" CHEZMOI_CONFIG_FILE="$CHEZMOI_CFG" \
        bash "$script"
    [[ "$output" == *'Conflicting XDG environment detected'* ]]
    [[ "$output" == *'unset XDG_CONFIG_HOME'* ]]

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"raven"}' \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_before_01-backup-dotfiles.sh.tmpl" \
        > "$raven_script"
    # shellcheck disable=SC2016
    grep -Fq 'export XDG_CACHE_HOME="${XDG_CACHE_HOME:-/ptmp/${USER:-$(id -un)}/.cache}"' "$raven_script"
}

@test "delete-snapshot.sh rejects traversal, bad formats, and escaping or internal symlinks" {
    local snaps="$BATS_TEST_TMPDIR/snaps"
    local escape="$BATS_TEST_TMPDIR/escape"
    mkdir -p "$snaps/2026-11-01/12-00-00" "$escape"
    ln -s "$escape" "$snaps/2026-11-01/12-00-01"
    ln -s "$snaps/2026-11-01/12-00-00" "$snaps/2026-11-01/12-00-02"

    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '../escape'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/../../escape'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" 'not-a-date'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/12-00-01'
    run ! bash "$ROOT/.github/scripts/delete-snapshot.sh" "$snaps" '2026-11-01/12-00-02'
    [ -d "$escape" ]
    [ -d "$snaps/2026-11-01/12-00-00" ]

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

@test "mise install script trusts config before checking token --raw and never leaks tokens" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local fake_home="$BATS_TEST_TMPDIR/home"
    local log="$BATS_TEST_TMPDIR/mise.log"
    local script="$BATS_TEST_TMPDIR/install-mise.sh"
    mkdir -p "$bin" "$fake_home/.config/mise"
    : > "$fake_home/.config/mise/config.toml"

    cat > "$bin/mise" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$log"
if [ "\$1 \$2 \$3" = 'token github --raw' ]; then
    if [ "\${FAKE_NO_TOKEN:-0}" = 1 ]; then exit 1; fi
    printf 'ghp_secret_token\n'
fi
EOF
    chmod +x "$bin/mise"

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data "{\"tools\":{\"brew\":\"\",\"mise\":\"$bin/mise\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_04-install-mise-tools.sh.tmpl" \
        > "$script"

    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
    [[ "$output" != *'ghp_secret_token'* ]]
    local trust_line token_line
    trust_line="$(grep -n '^trust ' "$log" | head -n 1 | cut -d: -f1)"
    token_line="$(grep -n '^token github --raw$' "$log" | head -n 1 | cut -d: -f1)"
    [ "$trust_line" -lt "$token_line" ]

    # Missing token warns cleanly and still runs mise install
    : > "$log"
    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        FAKE_NO_TOKEN=1 HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
    [[ "$output" == *'continuing unauthenticated'* ]]
    grep -Fxq 'install' "$log"
    grep -Fxq 'prune -y' "$log"
}

@test "homebrew package script sets XDG_CONFIG_HOME and brew/code PATH before bundle install" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local fake_home="$BATS_TEST_TMPDIR/home"
    local log="$BATS_TEST_TMPDIR/brew.log"
    local script="$BATS_TEST_TMPDIR/install-brew-pkgs.sh"
    mkdir -p "$bin" "$fake_home"

    cat > "$bin/brew" <<EOF
#!/usr/bin/env bash
case "\$*" in
    shellenv|"shellenv bash")
        printf 'export PATH="%s:\$PATH"\n' "$bin"
        ;;
    "bundle check --no-upgrade --global")
        printf 'check XDG=%s PATH=%s\n' "\${XDG_CONFIG_HOME:-}" "\$PATH" >> "$log"
        exit 1
        ;;
    "bundle install --global")
        printf 'install XDG=%s PATH=%s\n' "\${XDG_CONFIG_HOME:-}" "\$PATH" >> "$log"
        exit 0
        ;;
esac
EOF
    chmod +x "$bin/brew"

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data "{\"chezmoi\":{\"os\":\"darwin\"},\"tools\":{\"brew\":\"$bin/brew\",\"code\":\"/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_02-install-homebrew-pkgs.sh.tmpl" \
        > "$script"

    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        HOME="$fake_home" PATH="/usr/bin:/bin" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
    grep -Fq "install XDG=$fake_home/.config " "$log"
    grep -Fq "$bin:" "$log"
    grep -Fq '/Applications/Visual Studio Code.app/Contents/Resources/app/bin' "$log"
}

@test "github auth script uses least-privilege gh login on Macs and bootstraps gh via mise on Linux" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local fake_home="$BATS_TEST_TMPDIR/home"
    local log="$BATS_TEST_TMPDIR/calls.log"
    local mac_script="$BATS_TEST_TMPDIR/setup-gh-mac.sh"
    local linux_script="$BATS_TEST_TMPDIR/setup-gh-linux.sh"
    mkdir -p "$bin" "$fake_home/.config/mise"
    : > "$fake_home/.config/mise/config.toml"

    cat > "$bin/gh" <<EOF
#!/usr/bin/env bash
printf 'gh %s\n' "\$*" >> "$log"
if [ "\$1 \$2" = 'auth status' ]; then
    [ "\${FAKE_AUTHED:-0}" = 1 ] && exit 0
    exit 1
fi
exit 0
EOF
    cat > "$bin/mise" <<EOF
#!/usr/bin/env bash
printf 'mise %s\n' "\$*" >> "$log"
if [ "\$1 \$2" = 'which gh' ]; then
    printf '%s\n' "$bin/gh"
fi
exit 0
EOF
    chmod +x "$bin/gh" "$bin/mise"

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data "{\"hostname\":\"mac-studio-m5\",\"headless\":false,\"chezmoi\":{\"os\":\"darwin\"},\"tools\":{\"brew\":\"\",\"gh\":\"$bin/gh\",\"mise\":\"$bin/mise\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_once_after_03-setup-github-auth.sh.tmpl" \
        > "$mac_script"

    grep -Fq -- '-h github.com -p https --skip-ssh-key -s workflow -w' "$mac_script"
    run ! grep -Eq -- '--insecure-storage|admin:public_key|admin:ssh_signing_key' "$mac_script"

    # Already authenticated (e.g. macbook-air-m2) is a clean no-op
    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        FAKE_AUTHED=1 HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$mac_script"
    [[ "$output" == *'already authenticated'* ]]
    run ! grep -q 'auth login' "$log"

    # Unauthenticated non-TTY warns cleanly instead of hanging/failing
    : > "$log"
    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        FAKE_AUTHED=0 HOME="$fake_home" CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$mac_script" < /dev/null
    [[ "$output" == *'no interactive TTY'* ]]

    # Fresh headless Linux (raven) without gh bootstraps gh via mise and sets headless env
    : > "$log"
    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data "{\"hostname\":\"raven\",\"headless\":true,\"havesudo\":false,\"chezmoi\":{\"os\":\"linux\"},\"tools\":{\"brew\":\"\",\"gh\":\"nonexistent_gh\",\"mise\":\"$bin/mise\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_once_after_03-setup-github-auth.sh.tmpl" \
        > "$linux_script"
    grep -Fq 'GH_BROWSER=false BROWSER=false DBUS_SESSION_BUS_ADDRESS=""' "$linux_script"

    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        FAKE_AUTHED=1 HOME="$fake_home" PATH="/usr/bin:/bin" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$linux_script"
    grep -Fq "mise trust $fake_home/.config/mise/config.toml" "$log"
    grep -Fxq 'mise install gh' "$log"
    grep -Fxq 'mise which gh' "$log"
    grep -Fxq 'gh auth status -h github.com' "$log"
}

@test "cluster SSH key script skips non-TTY/existing keys and degrades gracefully when off-VPN" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local fake_home="$BATS_TEST_TMPDIR/home"
    local ssh_log="$BATS_TEST_TMPDIR/ssh.log"
    local script="$BATS_TEST_TMPDIR/setup-ssh.sh"
    mkdir -p "$bin" "$fake_home"

    cat > "$bin/ssh-keygen" <<'EOF'
#!/usr/bin/env bash
key_file=""
while [ "$#" -gt 0 ]; do
    if [ "$1" = "-f" ]; then
        key_file="$2"
        shift 2
        continue
    fi
    shift
done
printf 'PRIVATE\n' > "$key_file"
printf 'ssh-rsa AAAAB3TestKey comment\n' > "$key_file.pub"
EOF
    cat > "$bin/ssh-copy-id" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$ssh_log"
exit 255
EOF
    chmod +x "$bin/ssh-keygen" "$bin/ssh-copy-id"

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"mac-studio-m5","owner":"personal","chezmoi":{"os":"darwin"}}' \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_once_after_05-setup-ssh-keys.sh.tmpl" \
        > "$script"

    # Non-TTY run warns cleanly without invoking ssh-keygen or creating keys
    run -0 env HOME="$fake_home" PATH="$bin:/usr/bin:/bin" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script" < /dev/null
    [[ "$output" == *'no interactive TTY'* ]]
    [ ! -e "$fake_home/.ssh/id_rsa_mpimg" ]
    [ ! -e "$fake_home/.ssh/id_rsa_mpiib" ]

    # Interactive TTY run generates keys, passes ControlMaster=no, and stops after unreachable jump host geniux
    run -0 env HOME="$fake_home" PATH="$bin:/usr/bin:/bin" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" python3 -c '
import os, pty, subprocess, sys
m, s = pty.openpty()
p = subprocess.Popen(sys.argv[1:], stdin=s, stdout=s, stderr=s, close_fds=True)
os.close(s)
while True:
    try:
        d = os.read(m, 4096)
        if not d:
            break
        sys.stdout.buffer.write(d)
    except OSError:
        break
os.close(m)
sys.exit(p.wait())
' bash "$script"
    [ -f "$fake_home/.ssh/id_rsa_mpimg" ]
    [ -f "$fake_home/.ssh/id_rsa_mpiib" ]
    [[ "$output" == *'ssh-copy-id -i'* ]]
    grep -Fq -- '-o ConnectTimeout=10 -o ControlMaster=no -o ControlPersist=no' "$ssh_log"
    [ "$(grep -c -- '-- geniux' "$ssh_log")" -eq 1 ]
    run ! grep -q 'bohemianrhapsody' "$ssh_log"

    # Re-running when keys already exist should be a no-op (even non-TTY)
    : > "$ssh_log"
    run -0 env HOME="$fake_home" PATH="$bin:/usr/bin:/bin" \
        CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script" < /dev/null
    [ ! -s "$ssh_log" ]
}

@test "install.sh rejects missing or invalid flags and documents -b branch option" {
    run ! bash "$ROOT/install.sh"
    [[ "$output" == *'-b BRANCH'* ]]

    run ! bash "$ROOT/install.sh" -g t-silvers -b
    [[ "$output" == *'-b BRANCH'* ]]

    run ! env -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/other-config" \
        HOME="$BATS_TEST_TMPDIR/home" bash "$ROOT/install.sh" -g t-silvers
    [[ "$output" == *'Conflicting XDG environment detected'* ]]
    [[ "$output" == *'unset XDG_CONFIG_HOME'* ]]
}

@test "check_xdg_home_dirs accepts unset, matching, trailing-slash, symlinked, and custom cache paths" {
    local real_home="$BATS_TEST_TMPDIR/real-home"
    local link_home="$BATS_TEST_TMPDIR/link-home"
    mkdir -p "$real_home"
    ln -s "$real_home" "$link_home"

    # Unset XDG_* and custom XDG_CACHE_HOME are allowed
    # shellcheck disable=SC2016
    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        XDG_CACHE_HOME="$BATS_TEST_TMPDIR/custom-cache" HOME="$real_home" \
        bash -euo pipefail -c 'source "$1"; check_xdg_home_dirs' -- "$ROOT/utils.sh"

    # Matching paths with trailing or internal duplicate slashes are allowed even before directories exist
    # shellcheck disable=SC2016
    run -0 env HOME="$real_home/" \
        XDG_CONFIG_HOME="$real_home/.config/" \
        XDG_DATA_HOME="$real_home/.local//share//" \
        XDG_STATE_HOME="$real_home//.local/state/" \
        bash -euo pipefail -c 'source "$1"; check_xdg_home_dirs' -- "$ROOT/utils.sh"

    # Fresh symlinked HOME (e.g. HPC /home/u -> /u/u) is allowed even before ~/.config exists
    # shellcheck disable=SC2016
    run -0 env HOME="$link_home" \
        XDG_CONFIG_HOME="$real_home/.config" \
        XDG_DATA_HOME="$real_home/.local/share" \
        XDG_STATE_HOME="$real_home/.local/state" \
        bash -euo pipefail -c 'source "$1"; check_xdg_home_dirs' -- "$ROOT/utils.sh"

    # Conflicting XDG_DATA_HOME or XDG_STATE_HOME fails loudly
    # shellcheck disable=SC2016
    run ! env -u XDG_CONFIG_HOME \
        XDG_DATA_HOME="$BATS_TEST_TMPDIR/other-data" \
        XDG_STATE_HOME="$BATS_TEST_TMPDIR/other-state" \
        HOME="$real_home" \
        bash -euo pipefail -c 'source "$1"; check_xdg_home_dirs' -- "$ROOT/utils.sh"
    [[ "$output" == *'XDG_DATA_HOME'* ]]
    [[ "$output" == *'XDG_STATE_HOME'* ]]
    [[ "$output" == *'unset XDG_DATA_HOME XDG_STATE_HOME'* ]]
}

@test "Taskfile delete-snapshots falls back to ~/.cache when XDG_CACHE_HOME is unset" {
    local fake_home="$BATS_TEST_TMPDIR/home"
    mkdir -p "$fake_home/.cache/snapshots/dotfiles/2026-12-14/12-00-00"

    run -0 env -u XDG_CACHE_HOME HOME="$fake_home" \
        task -d "$ROOT" --dry --yes delete-snapshots DATE=2026-12-14/12-00-00
    [[ "$output" == *"$fake_home/.cache/snapshots/dotfiles"* ]]
}

@test "homebrew installer script fails non-zero when curl download fails" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local script="$BATS_TEST_TMPDIR/install-homebrew.sh"
    mkdir -p "$bin"
    printf '#!/usr/bin/env bash\nexit 22\n' > "$bin/curl"
    chmod +x "$bin/curl"

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"tools":{"brew":"/nonexistent/brew"}}' \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_once_after_01-install-homebrew.sh.tmpl" \
        > "$script"

    run ! env PATH="$bin:/usr/bin:/bin" CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
}

@test "notion setup script degrades gracefully when missing or unauthenticated non-TTY" {
    local bin="$BATS_TEST_TMPDIR/bin"
    local script="$BATS_TEST_TMPDIR/setup-notion.sh"
    mkdir -p "$bin"
    cat > "$bin/ntn" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = whoami ]; then
    [ "${FAKE_AUTHED:-0}" = 1 ] && exit 0
    exit 1
fi
exit 0
EOF
    chmod +x "$bin/ntn"

    SMOKE=1 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data "{\"tools\":{\"notion_cli\":\"$bin/ntn\"}}" \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_once_after_02-setup-notion-cli.sh.tmpl" \
        > "$script"

    run -0 env FAKE_AUTHED=1 CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script"
    [[ "$output" == *'already authenticated'* ]]

    run -0 env FAKE_AUTHED=0 CHEZMOI_SOURCE_DIR="$ROOT/home" bash "$script" < /dev/null
    [[ "$output" == *'no interactive TTY'* ]]
}
