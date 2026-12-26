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
    export ROOT PYTHON_BIN
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    PYTHON_BIN="$(mise which python 2>/dev/null || command -v python3)"
    export SMOKE=1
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
    CHEZMOI_DEST_JSON="${CHEZMOI_DEST//\\/\\\\}"
    CHEZMOI_DEST_JSON="${CHEZMOI_DEST_JSON//\"/\\\"}"
    SOCK_DIR=""
    mkdir -p "$CHEZMOI_DEST"
}

teardown() {
    if [ -n "${SOCK_DIR:-}" ]; then
        rm -rf "$SOCK_DIR"
    fi
}

@test "chezmoi classifies hostnames, owners, and sudo access" {
    local cases=(
        'raven01|raven|mpcdf|false'
        'viper02|viper|mpcdf|false'
        'logan-1|logan-1|mpiib|true'
        'geniux|geniux|mpimg|false'
        'unknown-box|unknown-box|personal|false'
    )
    local entry raw expected_host expected_owner expected_sudo
    for entry in "${cases[@]}"; do
        IFS='|' read -r raw expected_host expected_owner expected_sudo <<< "$entry"
        run -0 chezmoi_init_isolated execute-template --init \
            --override-data "{\"chezmoi\":{\"os\":\"linux\",\"hostname\":\"$raw\"}}" \
            --file -- "$ROOT/home/.chezmoi.toml.tmpl"
        [[ "$output" == *"hostname = \"$expected_host\""* ]]
        [[ "$output" == *"owner = \"$expected_owner\""* ]]
        [[ "$output" == *"havesudo = $expected_sudo"* ]]
    done
}

@test "chezmoiignore gates secrets, personal configs, sudo scripts, and per-Mac extras" {
    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' \
        managed --include=files,scripts
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.config/mise/conf.d/10-macos-packages.toml'* ]]
    [[ "$output" != *'.config/mise/conf.d/20-macos-extra-apps.toml'* ]]
    [[ "$output" == *'.chezmoiscripts/write-krb5.sh'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"macbook-pro-m4","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' \
        managed --include=files,scripts
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.config/mise/conf.d/20-macos-extra-apps.toml'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"work-mac","owner":"mpiib","havesudo":true,"chezmoi":{"os":"darwin"}}' \
        managed --include=files,scripts
    [[ "$output" != *'.config/nono'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"raven","owner":"mpcdf","havesudo":false,"shell":"bash","chezmoi":{"os":"linux"}}' \
        managed --include=files,scripts
    [[ "$output" != *'.netrc'* ]]
    [[ "$output" != *'.config/nono'* ]]
    [[ "$output" != *'.config/mise/conf.d'* ]]
    [[ "$output" != *'write-krb5.sh'* ]]
}

@test "chezmoi apply --dry-run succeeds offline for macOS and Linux cluster profiles" {
    run -0 chezmoi_isolated --exclude=externals \
        --override-data "{\"hostname\":\"macbook-air-m2\",\"owner\":\"personal\",\"havesudo\":true,\"testing\":true,\"shell\":\"zsh\",\"chezmoi\":{\"os\":\"darwin\",\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        apply --dry-run --force --no-pager

    run -0 chezmoi_isolated --exclude=externals \
        --override-data "{\"hostname\":\"macbook-pro-m4\",\"owner\":\"personal\",\"havesudo\":true,\"testing\":true,\"shell\":\"zsh\",\"chezmoi\":{\"os\":\"darwin\",\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        apply --dry-run --force --no-pager

    run -0 chezmoi_isolated --exclude=externals \
        --override-data "{\"hostname\":\"raven\",\"owner\":\"mpcdf\",\"havesudo\":false,\"testing\":true,\"shell\":\"bash\",\"chezmoi\":{\"os\":\"linux\",\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        apply --dry-run --force --no-pager
}

@test "rendered ssh config parses with ssh -G and guards UseKeychain and cluster hosts" {
    local linux_cfg="$BATS_TEST_TMPDIR/ssh_config_linux"
    local work_mac_cfg="$BATS_TEST_TMPDIR/ssh_config_work_mac"
    local mac_cfg="$BATS_TEST_TMPDIR/ssh_config_mac"

    chezmoi_isolated \
        --override-data "{\"hostname\":\"raven\",\"owner\":\"mpcdf\",\"chezmoi\":{\"os\":\"linux\",\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$linux_cfg"
    run ! grep -q 'UseKeychain yes' "$linux_cfg"
    run ! grep -Eq 'mpcdf\.mpg\.de|mpiib-berlin\.mpg\.de|molgen\.mpg\.de' "$linux_cfg"
    run -0 env HOME="$CHEZMOI_DEST" ssh -G -F "$linux_cfg" github.com
    grep -iq 'ignoreunknown usekeychain' <<< "$output"

    chezmoi_isolated \
        --override-data "{\"hostname\":\"work-mac\",\"owner\":\"mpiib\",\"chezmoi\":{\"os\":\"darwin\",\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$work_mac_cfg"
    run ! grep -Eq 'mpcdf\.mpg\.de|mpiib-berlin\.mpg\.de|molgen\.mpg\.de' "$work_mac_cfg"

    chezmoi_isolated \
        --override-data "{\"hostname\":\"macbook-pro-m4\",\"owner\":\"personal\",\"chezmoi\":{\"os\":\"darwin\",\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$mac_cfg"
    grep -q 'UseKeychain yes' "$mac_cfg"
    grep -q 'in.mpiib-berlin.mpg.de' "$mac_cfg"

    if [ "$(uname -s)" = 'Darwin' ]; then
        run -0 env HOME="$CHEZMOI_DEST" ssh -G -F "$work_mac_cfg" github.com
        run -0 env HOME="$CHEZMOI_DEST" ssh -G -F "$mac_cfg" logan-1
        grep -iq 'hostname logan-1.in.mpiib-berlin.mpg.de' <<< "$output"
    fi
}

@test "global mise config restricts all go-backend tools to go's OS gate" {
    run -0 "$PYTHON_BIN" - "$ROOT/home/dot_config/mise/config.toml" <<'PY'
import sys, tomllib
from pathlib import Path

tools = tomllib.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))["tools"]
go_os = tools["go"]["os"]
assert go_os == ["darwin"], f"expected go os=['darwin'], got {go_os!r}"
go_tools = {k: v for k, v in tools.items() if k.startswith("go:")}
assert go_tools, "expected at least one go:* tool"
bad = {k: v for k, v in go_tools.items() if not (isinstance(v, dict) and v.get("os") == go_os)}
assert not bad, f"go:* tools missing os={go_os!r}: {bad}"
PY
}

@test "software.json is a flat non-empty string map whose host overrides use default keys" {
    run -0 "$PYTHON_BIN" - "$ROOT/home/software.json" <<'PY'
import json, sys
from pathlib import Path

sw = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
assert isinstance(sw, dict) and isinstance(sw.get("default"), dict) and sw["default"]
defaults = set(sw["default"])
for host, tools in sw.items():
    assert isinstance(tools, dict), f"{host} must be an object"
    for key, val in tools.items():
        assert isinstance(val, str) and val, f"{host}.{key} must be a non-empty string"
        if host != "default":
            assert key in defaults, f"{host} overrides unknown key {key!r}"
PY
}

@test "macOS zsh login and interactive shells start cleanly under set -u and deduplicate PATH" {
    local zdot="$BATS_TEST_TMPDIR/zdot"
    local fake_home="$CHEZMOI_DEST"
    local fake_bin="$BATS_TEST_TMPDIR/vscode-bin"
    mkdir -p "$zdot" "$fake_bin"
    for f in zshenv zprofile zshrc; do
        chezmoi_isolated \
            --override-data '{"hostname":"macbook-pro-m4","havesudo":true,"shell":"zsh","tools":{"code":"code"},"chezmoi":{"os":"darwin"}}' \
            execute-template --file -- "$ROOT/home/dot_${f}.tmpl" > "$zdot/.$f"
    done
    grep -Fq '"/Applications/Visual Studio Code.app/Contents/Resources/app/bin"' "$zdot/.zprofile"

    # Login profile does not export EDITOR (avoids flipping Zsh to viins before /etc/zshrc)
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u VISUAL -u SUDO_EDITOR -u VSCODE_INJECTION -u VSCODE_IPC_HOOK_CLI \
        -u SSH_CONNECTION -u SSH_CLIENT -u SSH_TTY -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        HOME="$fake_home" ZDOTDIR="$zdot" \
        PATH=/usr/bin:/bin zsh -u -d -l -c 'printf "%s\n" "${EDITOR-unset}"'
    [ "$output" = 'unset' ]
    [ -z "$stderr" ]

    # Sourcing .zprofile twice deduplicates VS Code and ~/.local/bin PATH entries
    local zprofile_custom="$BATS_TEST_TMPDIR/zprofile_custom"
    chezmoi_isolated \
        --override-data "{\"hostname\":\"macbook-air-m2\",\"havesudo\":true,\"shell\":\"zsh\",\"tools\":{\"code\":\"$fake_bin/code\"},\"chezmoi\":{\"os\":\"darwin\"}}" \
        execute-template --file -- "$ROOT/home/dot_zprofile.tmpl" > "$zprofile_custom"
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        HOME="$fake_home" PATH=/usr/bin:/bin \
        zsh -u -d -c 'source "$1"; source "$1"; printf "%s\n" "$PATH"' -- "$zprofile_custom"
    [ -z "$stderr" ]
    [ "$(printf '%s\n' "$output" | tr ':' '\n' | grep -Fxc "$fake_bin")" -eq 1 ]
    [ "$(printf '%s\n' "$output" | tr ':' '\n' | grep -Fxc "$fake_home/.local/bin")" -eq 1 ]

    # Interactive shell starts cleanly under set -u and falls back to vi without code on PATH
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u VISUAL -u SUDO_EDITOR -u VSCODE_INJECTION -u VSCODE_IPC_HOOK_CLI \
        -u SSH_CONNECTION -u SSH_CLIENT -u SSH_TTY -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        TERM=xterm-256color HOME="$fake_home" ZDOTDIR="$zdot" PATH=/usr/bin:/bin \
        zsh -u -d -i -c 'printf "%s|%s|%s\n" "$EDITOR" "$VISUAL" "$SUDO_EDITOR"'
    [ "$output" = 'vi|vi|vi' ]
    [ -z "$stderr" ]
}

@test "macOS interactive zsh selects code --wait locally or over Remote-SSH" {
    local zdot="$BATS_TEST_TMPDIR/zdot"
    local fake_home="$CHEZMOI_DEST"
    local fake_bin="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$zdot" "$fake_bin"
    printf '#!/bin/sh\nexit 0\n' > "$fake_bin/code"
    chmod +x "$fake_bin/code"

    for f in zshenv zshrc; do
        chezmoi_isolated \
            --override-data '{"hostname":"macbook-pro-m4","havesudo":true,"shell":"zsh","tools":{"code":"code"},"chezmoi":{"os":"darwin"}}' \
            execute-template --file -- "$ROOT/home/dot_${f}.tmpl" > "$zdot/.$f"
    done

    SOCK_DIR="$(mktemp -d /tmp/df-ipc.XXXXXX)"
    local sock="$SOCK_DIR/ipc.sock"
    "$PYTHON_BIN" -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.close()' "$sock"

    # Local macOS terminal with code on PATH -> code --wait
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u VISUAL -u SUDO_EDITOR -u VSCODE_INJECTION -u VSCODE_IPC_HOOK_CLI \
        -u SSH_CONNECTION -u SSH_CLIENT -u SSH_TTY -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        TERM=xterm-256color HOME="$fake_home" ZDOTDIR="$zdot" PATH="$fake_bin:/usr/bin:/bin" \
        zsh -u -d -i -c 'printf "%s|%s|%s\n" "$EDITOR" "$VISUAL" "$SUDO_EDITOR"'
    [ "$output" = 'code --wait|code --wait|vi' ]
    [ -z "$stderr" ]

    # Plain SSH to macOS clears stale VISUAL and VSCODE_INJECTION -> vi
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u SUDO_EDITOR -u VSCODE_IPC_HOOK_CLI -u SSH_CLIENT -u SSH_TTY \
        -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        TERM=xterm-256color SSH_CONNECTION='1.2.3.4 1234 5.6.7.8 22' \
        VISUAL='code --wait' VSCODE_INJECTION=1 \
        HOME="$fake_home" ZDOTDIR="$zdot" PATH="$fake_bin:/usr/bin:/bin" \
        zsh -u -d -i -c 'printf "%s|%s|%s\n" "$EDITOR" "$VISUAL" "$SUDO_EDITOR"'
    [ "$output" = 'vi|vi|vi' ]
    [ -z "$stderr" ]

    # macOS Remote-SSH with live IPC socket -> code --wait
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u VISUAL -u SUDO_EDITOR -u VSCODE_INJECTION -u SSH_CLIENT -u SSH_TTY \
        -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        TERM=xterm-256color SSH_CONNECTION='1.2.3.4 1234 5.6.7.8 22' \
        VSCODE_IPC_HOOK_CLI="$sock" \
        HOME="$fake_home" ZDOTDIR="$zdot" PATH="$fake_bin:/usr/bin:/bin" \
        zsh -u -d -i -c 'printf "%s|%s|%s\n" "$EDITOR" "$VISUAL" "$SUDO_EDITOR"'
    [ "$output" = 'code --wait|code --wait|vi' ]
    [ -z "$stderr" ]

    # TERM=dumb falls back to vi even locally with stale EDITOR/VISUAL
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u SUDO_EDITOR -u VSCODE_INJECTION -u VSCODE_IPC_HOOK_CLI \
        -u SSH_CONNECTION -u SSH_CLIENT -u SSH_TTY -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        TERM=dumb EDITOR='code --wait' VISUAL='code --wait' \
        HOME="$fake_home" ZDOTDIR="$zdot" PATH="$fake_bin:/usr/bin:/bin" \
        zsh -u -d -i -c 'printf "%s|%s|%s\n" "$EDITOR" "$VISUAL" "$SUDO_EDITOR"'
    [ "$output" = 'vi|vi|vi' ]
    [ -z "$stderr" ]
}

@test "nested macOS zsh inheriting EDITOR=vi keeps emacs keymap and Delete/Home/End bindings" {
    local zdot="$BATS_TEST_TMPDIR/zdot"
    mkdir -p "$zdot"
    for f in zshenv zshrc; do
        chezmoi_isolated \
            --override-data '{"hostname":"macbook-pro-m4","havesudo":true,"shell":"zsh","chezmoi":{"os":"darwin"}}' \
            execute-template --file -- "$ROOT/home/dot_${f}.tmpl" > "$zdot/.$f"
    done

    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u VISUAL -u SUDO_EDITOR -u VSCODE_INJECTION -u VSCODE_IPC_HOOK_CLI \
        -u SSH_CLIENT -u SSH_TTY -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        TERM=xterm-256color EDITOR=vi SSH_CONNECTION='1.2.3.4 1234 5.6.7.8 22' \
        HOME="$CHEZMOI_DEST" ZDOTDIR="$zdot" PATH=/usr/bin:/bin \
        zsh -u -d -i -c 'bindkey -lL main; for k in "^[[3~" "^[OH" "^[[H" "^[OF" "^[[F"; do bindkey "$k"; done'
    [[ "$output" == *'bindkey -A emacs main'* ]]
    [[ "$output" == *'"^[[3~" delete-char'* ]]
    [[ "$output" == *'"^[OH" beginning-of-line'* ]]
    [[ "$output" == *'"^[[H" beginning-of-line'* ]]
    [[ "$output" == *'"^[OF" end-of-line'* ]]
    [[ "$output" == *'"^[[F" end-of-line'* ]]
    [ -z "$stderr" ]
}

@test "Linux interactive bash selects code --wait only with a live VS Code IPC socket" {
    local rc="$BATS_TEST_TMPDIR/rc"
    local fake_bin="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$fake_bin"
    printf '#!/bin/sh\nexit 0\n' > "$fake_bin/code"
    chmod +x "$fake_bin/code"

    chezmoi_isolated \
        execute-template '{{ template "startup/rc" (merge (dict "shell" "bash" "os" "linux" "hostname" "logan-1") .tools) }}' \
        > "$rc"

    SOCK_DIR="$(mktemp -d /tmp/df-ipc.XXXXXX)"
    local sock="$SOCK_DIR/ipc.sock"
    "$PYTHON_BIN" -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.close()' "$sock"

    # Fake code without socket clears stale VSCODE_INJECTION and VISUAL -> vi
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u SUDO_EDITOR -u VSCODE_IPC_HOOK_CLI \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u RIPGREP_CONFIG_PATH \
        TERM=xterm-256color VSCODE_INJECTION=1 VISUAL='code --wait' \
        HOME="$CHEZMOI_DEST" PATH="$fake_bin:/usr/bin:/bin" \
        bash --rcfile "$rc" -i -c 'printf "%s|%s|%s\n" "$EDITOR" "$VISUAL" "$SUDO_EDITOR"'
    [ "$output" = 'vi|vi|vi' ]

    # Fake code + live IPC socket -> code --wait
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u VISUAL -u SUDO_EDITOR -u VSCODE_INJECTION \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u RIPGREP_CONFIG_PATH \
        TERM=xterm-256color VSCODE_IPC_HOOK_CLI="$sock" \
        HOME="$CHEZMOI_DEST" PATH="$fake_bin:/usr/bin:/bin" \
        bash --rcfile "$rc" -i -c 'printf "%s|%s|%s\n" "$EDITOR" "$VISUAL" "$SUDO_EDITOR"'
    [ "$output" = 'code --wait|code --wait|vi' ]

    # TERM=dumb falls back to vi even with live IPC socket
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u VISUAL -u SUDO_EDITOR -u VSCODE_INJECTION \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u RIPGREP_CONFIG_PATH \
        TERM=dumb VSCODE_IPC_HOOK_CLI="$sock" \
        HOME="$CHEZMOI_DEST" PATH="$fake_bin:/usr/bin:/bin" \
        bash --rcfile "$rc" -i -c 'printf "%s|%s|%s\n" "$EDITOR" "$VISUAL" "$SUDO_EDITOR"'
    [ "$output" = 'vi|vi|vi' ]
}

@test "Linux cluster bash sets /ptmp cache under set -u and skips rc when non-interactive" {
    local profile="$BATS_TEST_TMPDIR/profile"
    local rc="$BATS_TEST_TMPDIR/rc"
    chezmoi_isolated \
        execute-template '{{ template "startup/profile" (merge (dict "shell" "bash" "os" "linux" "hostname" "raven") .tools) }}' \
        > "$profile"
    chezmoi_isolated \
        execute-template '{{ template "startup/rc" (merge (dict "shell" "bash" "os" "linux" "hostname" "raven") .tools) }}' \
        > "$rc"

    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u RIPGREP_CONFIG_PATH \
        HOME="$CHEZMOI_DEST" PATH=/usr/bin:/bin \
        bash --noprofile --norc -u -c 'source "$1"; printf "%s\n" "$XDG_CACHE_HOME"' -- "$profile"
    [ "$output" = "/ptmp/$USER/.cache" ]
    [ -z "$stderr" ]
    run ! grep -Fq 'Visual Studio' "$profile"

    # Non-interactive bash returns early from rc before running raven's module use
    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u RIPGREP_CONFIG_PATH \
        HOME="$CHEZMOI_DEST" PATH=/usr/bin:/bin \
        bash --noprofile --norc -u -c 'source "$1"' -- "$rc"
    [ -z "$output" ]
    [ -z "$stderr" ]
}
