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

@test "chezmoi normalizes cluster hostnames and gates Mac/cluster managed targets" {
    run -0 chezmoi_init_isolated execute-template --init \
        --override-data '{"chezmoi":{"os":"linux","hostname":"raven01"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl"
    [[ "$output" == *'hostname = "raven"'* ]]
    [[ "$output" == *'owner = "mpcdf"'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' managed
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.apm/apm.yml'* ]]
    [[ "$output" == *'.codex/hooks.json'* ]]
    [[ "$output" == *'.gemini/config/hooks.json'* ]]
    [[ "$output" == *'.config/mise/conf.d/10-macos-packages.toml'* ]]
    [[ "$output" == *'.config/mise/hooks/sync-opengrep-rules.sh'* ]]
    [[ "$output" == *'.config/mise/hooks/sync-osv-db.sh'* ]]
    [[ "$output" != *'.config/mise/conf.d/20-macos-extra-apps.toml'* ]]
    [[ "$output" != *'.config/homebrew'* ]]
    [[ "$output" != *'.gemini/config/skills.json'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"macbook-pro-m4","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' managed
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.apm/apm.yml'* ]]
    [[ "$output" == *'.codex/hooks.json'* ]]
    [[ "$output" == *'.gemini/config/hooks.json'* ]]
    [[ "$output" == *'.config/mise/conf.d/10-macos-packages.toml'* ]]
    [[ "$output" == *'.config/mise/conf.d/20-macos-extra-apps.toml'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"work-mac","owner":"mpiib","havesudo":true,"chezmoi":{"os":"darwin"}}' managed
    [[ "$output" != *'.config/nono'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"raven","owner":"mpcdf","havesudo":false,"shell":"bash","chezmoi":{"os":"linux"}}' managed
    [[ "$output" != *'.config/nono'* ]]
    [[ "$output" != *'.apm'* ]]
    [[ "$output" != *'.codex'* ]]
    [[ "$output" != *'.gemini'* ]]
    [[ "$output" != *'.config/homebrew'* ]]
    [[ "$output" != *'.config/mise/conf.d'* ]]
    [[ "$output" == *'.config/mise/hooks/sync-opengrep-rules.sh'* ]]
    [[ "$output" == *'.config/mise/hooks/sync-osv-db.sh'* ]]
    [[ "$output" != *'.netrc'* ]]
    [[ "$output" != *'Developer'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]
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

@test "rendered ssh config is valid for ssh -G (guards UseKeychain and cluster hosts by platform/owner)" {
    local cfg="$BATS_TEST_TMPDIR/ssh_config"
    local mac_cfg="$BATS_TEST_TMPDIR/ssh_config_mac"
    local linux_cfg="$BATS_TEST_TMPDIR/ssh_config_linux"

    chezmoi_isolated \
        --override-data "{\"chezmoi\":{\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$cfg"
    run -0 env HOME="$CHEZMOI_DEST" ssh -G -F "$cfg" github.com
    grep -iq 'ignoreunknown usekeychain' <<< "$output"

    chezmoi_isolated \
        --override-data "{\"hostname\":\"macbook-pro-m4\",\"owner\":\"personal\",\"chezmoi\":{\"os\":\"darwin\",\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$mac_cfg"
    grep -q 'UseKeychain yes' "$mac_cfg"
    grep -q 'colima/ssh_config' "$mac_cfg"
    grep -q 'mpcdf.mpg.de' "$mac_cfg"
    grep -q 'in.mpiib-berlin.mpg.de' "$mac_cfg"
    grep -q 'molgen.mpg.de' "$mac_cfg"
    if [ "$(uname -s)" = 'Darwin' ]; then
        run -0 env HOME="$CHEZMOI_DEST" ssh -G -F "$mac_cfg" logan-1
        grep -iq 'hostname logan-1.in.mpiib-berlin.mpg.de' <<< "$output"
    fi

    chezmoi_isolated \
        --override-data "{\"hostname\":\"raven\",\"owner\":\"mpcdf\",\"chezmoi\":{\"os\":\"linux\",\"homeDir\":\"$CHEZMOI_DEST_JSON\"}}" \
        execute-template --file -- "$ROOT/home/dot_ssh/config.tmpl" > "$linux_cfg"
    run ! grep -q 'UseKeychain yes' "$linux_cfg"
    run ! grep -q 'colima/ssh_config' "$linux_cfg"
    run ! grep -Eq 'mpcdf\.mpg\.de|mpiib-berlin\.mpg\.de|molgen\.mpg\.de' "$linux_cfg"
    run -0 env HOME="$CHEZMOI_DEST" ssh -G -F "$linux_cfg" github.com
    grep -iq 'ignoreunknown usekeychain' <<< "$output"
}

@test "mise bootstrap package fragments split macbook-air-m2 base packages from other-Mac extras" {
    run -0 chezmoi_isolated \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' \
        execute-template --file -- "$ROOT/home/.chezmoiscripts/run_onchange_after_02-install-system-packages.sh.tmpl"
    [[ "$output" == *'10-macos-packages.toml hash:'* ]]
    [[ "$output" != *'20-macos-extra-apps.toml hash:'* ]]

    run -0 chezmoi_isolated \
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

    run -0 chezmoi_isolated execute-template --file -- "$tmpl"
    [[ "$output" == *'go=["darwin"]'* ]]
    [[ "$output" == *'go:github.com/t-silvers/plumb/cmd/plumb=["darwin"]'* ]]
    [[ "$output" != *'=unrestricted'* ]]
    [[ "$output" == *'quarto_platforms=["linux-arm64","linux-x64","macos-arm64","macos-x64"]'* ]]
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

@test "Linux cluster bash sets /ptmp cache default and omits macOS paths" {
    local profile="$BATS_TEST_TMPDIR/profile"
    local rc="$BATS_TEST_TMPDIR/rc"
    chezmoi_isolated \
        execute-template '{{ template "startup/profile" (merge (dict "shell" "bash" "os" "linux" "hostname" "raven") .tools) }}' \
        > "$profile"
    chezmoi_isolated \
        execute-template '{{ template "startup/rc" (merge (dict "shell" "bash" "os" "linux" "hostname" "raven") .tools) }}' \
        > "$rc"

    # shellcheck disable=SC2016
    run -0 env \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u RIPGREP_CONFIG_PATH \
        HOME="$CHEZMOI_DEST" PATH=/usr/bin:/bin \
        bash --noprofile --norc -c 'source "$1"; printf "%s\n" "$XDG_CACHE_HOME"' -- "$profile"
    [ "$output" = "/ptmp/$USER/.cache" ]
    run ! grep -Eq 'Visual Studio|lmstudio' "$profile"

    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u RIPGREP_CONFIG_PATH \
        HOME="$CHEZMOI_DEST" PATH=/usr/bin:/bin \
        bash --noprofile --norc -c 'source "$1"' -- "$rc"
    [ -z "$output" ]
    [ -z "$stderr" ]
}

@test "software.json stays a flat string map whose host overrides use default tool keys" {
    local tmpl="$BATS_TEST_TMPDIR/check-software.tmpl"
    cat > "$tmpl" <<'EOF'
{{- $sw := include "software.json" | fromJson -}}
{{- if not (kindIs "map" $sw) -}}{{ fail "software.json root must be a JSON object" }}{{- end -}}
{{- $def := get $sw "default" -}}
{{- if or (not (kindIs "map" $def)) (eq (len $def) 0) -}}{{ fail "software.json requires non-empty default map" }}{{- end -}}
{{- range $host, $tools := $sw -}}
  {{- if not (kindIs "map" $tools) -}}{{ fail (printf "software.json host %q must be a map" $host) }}{{- end -}}
  {{- range $k, $v := $tools -}}
    {{- if or (not (kindIs "string" $v)) (eq $v "") -}}
      {{ fail (printf "software.json %s.%s must be a non-empty string" $host $k) }}
    {{- end -}}
    {{- if and (ne $host "default") (not (hasKey $def $k)) -}}
      {{ fail (printf "software.json host %s overrides unknown tool key %q" $host $k) }}
    {{- end -}}
  {{- end -}}
{{- end -}}
ok={{ len $def }}
EOF

    run -0 chezmoi_isolated execute-template --file -- "$tmpl"
    [[ "$output" == ok=* ]]
}
