#!/usr/bin/env bats

bats_require_minimum_version 1.11.0

setup_file() {
    export ROOT
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    export SMOKE=1
    export CHEZMOI_CFG="$BATS_FILE_TMPDIR/chezmoi.toml"
    export DARWIN_MBA_CFG="$BATS_FILE_TMPDIR/macbook-air-m2.toml"
    export DARWIN_STUDIO_CFG="$BATS_FILE_TMPDIR/mac-studio-m5.toml"
    export LINUX_RAVEN_CFG="$BATS_FILE_TMPDIR/raven.toml"
    export LINUX_LOGAN_CFG="$BATS_FILE_TMPDIR/logan-1.toml"

    chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$CHEZMOI_CFG"
    chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"testing":true,"chezmoi":{"os":"darwin","arch":"arm64","hostname":"macbook-air-m2"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$DARWIN_MBA_CFG"
    chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"testing":true,"chezmoi":{"os":"darwin","arch":"arm64","hostname":"mac-studio-m5"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$DARWIN_STUDIO_CFG"
    chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"testing":true,"chezmoi":{"os":"linux","arch":"amd64","hostname":"raven01"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$LINUX_RAVEN_CFG"
    chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"testing":true,"chezmoi":{"os":"linux","arch":"amd64","hostname":"logan-1"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl" > "$LINUX_LOGAN_CFG"
}

@test "chezmoi resolves Apple Silicon, Intel Mac, and Linux cluster configs" {
    run -0 chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"testing":true,"chezmoi":{"os":"darwin","arch":"arm64","hostname":"mac-studio-m5"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl"
    [[ "$output" == *'arch = "arm64"'* ]]
    [[ "$output" == *'hostname = "mac-studio-m5"'* ]]
    [[ "$output" == *'owner = "personal"'* ]]
    [[ "$output" == *'havesudo = true'* ]]
    [[ "$output" == *'headless = false'* ]]
    [[ "$output" == *'brew = "/opt/homebrew/bin/brew"'* ]]
    [[ "$output" == *'code = "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"'* ]]
    [[ "$output" == *'gh = "/opt/homebrew/bin/gh"'* ]]
    [[ "$output" == *'mise = "/opt/homebrew/bin/mise"'* ]]
    [[ "$output" == *'notion_cli = "/opt/homebrew/bin/ntn"'* ]]
    [[ "$output" == *'ohmyposh = "/opt/homebrew/bin/oh-my-posh"'* ]]
    [[ "$output" == *'rclone = "/opt/homebrew/bin/rclone"'* ]]
    [[ "$output" == *'setup-keychain.sh'* ]]

    run -0 chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"testing":true,"chezmoi":{"os":"darwin","arch":"amd64","hostname":"intel-mac"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl"
    [[ "$output" == *'brew = "/usr/local/bin/brew"'* ]]
    [[ "$output" == *'code = "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"'* ]]
    [[ "$output" == *'rclone = "/usr/local/bin/rclone"'* ]]

    run -0 chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"chezmoi":{"os":"linux","arch":"amd64","hostname":"raven01"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl"
    [[ "$output" == *'hostname = "raven"'* ]]
    [[ "$output" == *'owner = "mpcdf"'* ]]
    [[ "$output" == *'gh = "gh"'* ]]
    [[ "$output" == *'mise = "mise"'* ]]
    [[ "$output" != *'brew = '* ]]
    [[ "$output" != *'setup-keychain.sh'* ]]

    # Sudo Linux workstation (logan-1) must also omit brew (Homebrew is macOS-only) and keychain hook
    run -0 chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"chezmoi":{"os":"linux","arch":"amd64","hostname":"logan-1"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl"
    [[ "$output" == *'hostname = "logan-1"'* ]]
    [[ "$output" == *'owner = "mpiib"'* ]]
    [[ "$output" == *'havesudo = true'* ]]
    [[ "$output" != *'brew = '* ]]
    [[ "$output" != *'setup-keychain.sh'* ]]

    # Unset LocalHostName (scutil exit 1) must fall back to .chezmoi.hostname instead of crashing
    local fake_bin="$BATS_TEST_TMPDIR/fake_scutil_bin"
    mkdir -p "$fake_bin"
    printf '#!/usr/bin/env bash\necho "LocalHostName: not set" >&2\nexit 1\n' > "$fake_bin/scutil"
    chmod +x "$fake_bin/scutil"
    run -0 env PATH="$fake_bin:$PATH" chezmoi --source "$ROOT" --refresh-externals=never execute-template --init \
        --override-data '{"chezmoi":{"os":"darwin","arch":"arm64","hostname":"Mac-Studio-Fallback"}}' \
        --file -- "$ROOT/home/.chezmoi.toml.tmpl"
    [[ "$output" == *'hostname = "mac-studio-fallback"'* ]]
    [[ "$output" == *'brew = "/opt/homebrew/bin/brew"'* ]]
}

@test "chezmoi gates Mac/cluster managed targets and scripts" {
    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","chezmoi":{"os":"darwin"}}' managed
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.apm/apm.yml'* ]]
    [[ "$output" == *'.codex/hooks.json'* ]]
    [[ "$output" == *'.gemini/config/hooks.json'* ]]
    [[ "$output" != *'.gemini/config/skills.json'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"mac-studio-m5","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin","arch":"arm64"}}' managed
    [[ "$output" == *'.config/nono/profiles/dev.json'* ]]
    [[ "$output" == *'.apm/apm.yml'* ]]
    [[ "$output" == *'.codex/hooks.json'* ]]
    [[ "$output" == *'.gemini/config/hooks.json'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"mac-studio-m5","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin","arch":"arm64"}}' managed -i scripts
    [[ "$output" == *'.chezmoiscripts/05-setup-ssh-keys.sh'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"work-mac","owner":"mpiib","havesudo":true,"chezmoi":{"os":"darwin"}}' managed
    [[ "$output" != *'.config/nono'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"work-mac","owner":"mpiib","havesudo":true,"chezmoi":{"os":"darwin"}}' managed -i scripts
    [[ "$output" != *'setup-ssh-keys'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"raven","owner":"mpcdf","havesudo":false,"shell":"bash","chezmoi":{"os":"linux"}}' managed
    [[ "$output" != *'.config/nono'* ]]
    [[ "$output" != *'.apm'* ]]
    [[ "$output" != *'.codex'* ]]
    [[ "$output" != *'.gemini'* ]]
    [[ "$output" != *'.config/homebrew'* ]]
    [[ "$output" != *'.netrc'* ]]
    [[ "$output" != *'Developer'* ]]
    [[ "$output" != *'.config/mise/README.md'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"raven","owner":"mpcdf","havesudo":false,"shell":"bash","chezmoi":{"os":"linux"}}' managed -i scripts
    [[ "$output" != *'setup-ssh-keys'* ]]
    [[ "$output" != *'homebrew'* ]]
    [[ "$output" != *'krb5'* ]]

    # Sudo Linux (logan-1) omits Homebrew configs/scripts but retains Kerberos config script
    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"logan-1","owner":"mpiib","havesudo":true,"shell":"bash","chezmoi":{"os":"linux"}}' managed
    [[ "$output" != *'.config/homebrew'* ]]
    [[ "$output" != *'.config/nono'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"hostname":"logan-1","owner":"mpiib","havesudo":true,"shell":"bash","chezmoi":{"os":"linux"}}' managed -i scripts
    [[ "$output" != *'homebrew'* ]]
    [[ "$output" != *'setup-ssh-keys'* ]]
    [[ "$output" == *'write-krb5.sh'* ]]
}

@test "chezmoi apply --dry-run succeeds offline for macOS and Linux cluster profiles and enforces SSH permissions" {
    local dest="$BATS_TEST_TMPDIR/home"
    mkdir -p "$dest"

    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$DARWIN_MBA_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"shell":"zsh","chezmoi":{"os":"darwin","arch":"arm64"}}' \
        apply --dry-run --force --no-pager

    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$DARWIN_STUDIO_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"shell":"zsh","chezmoi":{"os":"darwin","arch":"arm64"}}' \
        apply --dry-run --force --no-pager

    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$LINUX_RAVEN_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"shell":"bash","chezmoi":{"os":"linux","arch":"amd64"}}' \
        apply --dry-run --force --no-pager

    run -0 env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        HOME="$dest" chezmoi --source "$ROOT" --destination "$dest" \
        --config "$LINUX_LOGAN_CFG" --refresh-externals=never --exclude=externals \
        --override-data '{"shell":"bash","chezmoi":{"os":"linux","arch":"amd64"}}' \
        apply --dry-run --force --no-pager

    # Even under Linux UPG umask 002, ~/.ssh must be 0700 and ~/.ssh/config must be 0600
    local perm_dest="$BATS_TEST_TMPDIR/perm-home"
    mkdir -p "$perm_dest"
    # shellcheck disable=SC2016
    run -0 bash -c '
        umask 002
        env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
            HOME="$1" chezmoi --source "$2" --destination "$1" \
            --config "$3" --refresh-externals=never \
            --include=dirs,files --exclude=scripts,externals \
            --override-data '\''{"shell":"bash","chezmoi":{"os":"linux","arch":"amd64"}}'\'' \
            apply --force --no-pager -- "$1/.ssh" "$1/.ssh/config"
    ' -- "$perm_dest" "$ROOT" "$LINUX_LOGAN_CFG"
    local ssh_dir_mode ssh_cfg_mode
    ssh_dir_mode="$(python3 -c 'import os, sys; print(f"{os.stat(sys.argv[1]).st_mode & 0o777:04o}")' "$perm_dest/.ssh")"
    ssh_cfg_mode="$(python3 -c 'import os, sys; print(f"{os.stat(sys.argv[1]).st_mode & 0o777:04o}")' "$perm_dest/.ssh/config")"
    [ "$ssh_dir_mode" = "0700" ]
    [ "$ssh_cfg_mode" = "0600" ]
}

@test "rendered ssh config is valid for ssh -G (orders Host * last and guards macOS/cluster hosts)" {
    local cfg="$BATS_TEST_TMPDIR/ssh_config"
    local mac_cfg="$BATS_TEST_TMPDIR/ssh_config_mac"
    local linux_cfg="$BATS_TEST_TMPDIR/ssh_config_linux"
    local fresh_home="$BATS_TEST_TMPDIR/fresh_home"
    mkdir -p "$fresh_home"

    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        execute-template --file -- "$ROOT/home/private_dot_ssh/private_config.tmpl" > "$cfg"
    run -0 ssh -G -F "$cfg" github.com
    grep -iq '^user git$' <<< "$output"
    grep -iq '^identitiesonly yes$' <<< "$output"
    grep -iEq '^controlmaster (no|false)$' <<< "$output"

    chezmoi --source "$ROOT" --config "$DARWIN_STUDIO_CFG" --refresh-externals=never \
        --override-data "{\"chezmoi\":{\"os\":\"darwin\",\"homeDir\":\"$fresh_home\"}}" \
        execute-template --file -- "$ROOT/home/private_dot_ssh/private_config.tmpl" > "$mac_cfg"
    grep -q 'UseKeychain yes' "$mac_cfg"
    grep -q 'colima/ssh_config' "$mac_cfg"
    grep -q 'mpcdf.mpg.de' "$mac_cfg"
    grep -q 'in.mpiib-berlin.mpg.de' "$mac_cfg"
    grep -q 'molgen.mpg.de' "$mac_cfg"
    # Host * must come after Host github.com so per-host directives take precedence
    local gh_line star_line
    gh_line="$(grep -n '^Host github.com$' "$mac_cfg" | cut -d: -f1)"
    star_line="$(grep -n '^Host \*$' "$mac_cfg" | cut -d: -f1)"
    [ "$gh_line" -lt "$star_line" ]
    if [ "$(uname -s)" = 'Darwin' ]; then
        run -0 ssh -G -F "$mac_cfg" logan-1
        grep -iq 'hostname logan-1.in.mpiib-berlin.mpg.de' <<< "$output"
    fi

    chezmoi --source "$ROOT" --config "$LINUX_RAVEN_CFG" --refresh-externals=never \
        --override-data '{"chezmoi":{"os":"linux"}}' \
        execute-template --file -- "$ROOT/home/private_dot_ssh/private_config.tmpl" > "$linux_cfg"
    run ! grep -q 'UseKeychain yes' "$linux_cfg"
    run ! grep -q 'colima/ssh_config' "$linux_cfg"
    run ! grep -Eq 'mpcdf\.mpg\.de|mpiib-berlin\.mpg\.de|molgen\.mpg\.de' "$linux_cfg"
    run -0 ssh -G -F "$linux_cfg" github.com
    grep -iq '^user git$' <<< "$output"
    grep -iq '^identitiesonly yes$' <<< "$output"
    grep -iEq '^controlmaster (no|false)$' <<< "$output"
}

@test "rendered git config parses cleanly and wires GitHub HTTPS credentials to gh" {
    local mac_git="$BATS_TEST_TMPDIR/gitconfig_mac"
    local linux_git="$BATS_TEST_TMPDIR/gitconfig_linux"

    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"chezmoi":{"os":"darwin"},"tools":{"gh":"/opt/homebrew/bin/gh"}}' \
        execute-template --file -- "$ROOT/home/dot_config/git/config.tmpl" > "$mac_git"
    run -0 git config --file "$mac_git" --list
    [[ "$output" == *'credential.https://github.com.helper='* ]]
    [[ "$output" == *'/opt/homebrew/bin/gh auth git-credential'* ]]
    [[ "$output" == *'credential.https://gist.github.com.helper='* ]]

    chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"chezmoi":{"os":"linux"},"tools":{"gh":"nonexistent_gh_bin"}}' \
        execute-template --file -- "$ROOT/home/dot_config/git/config.tmpl" > "$linux_git"
    run -0 git config --file "$linux_git" --list
    [[ "$output" == *'.local/share/mise/shims'* ]]
    [[ "$output" == *'nonexistent_gh_bin auth git-credential'* ]]
    [[ "$output" != *'linuxbrew'* ]]

    # Space-containing gh path must be shell-quoted inside git config
    local spaced_git="$BATS_TEST_TMPDIR/gitconfig_spaced"
    chezmoi --source "$ROOT" --config "$DARWIN_STUDIO_CFG" --refresh-externals=never \
        --override-data '{"chezmoi":{"os":"darwin"},"tools":{"gh":"/tmp/my tools/gh"}}' \
        execute-template --file -- "$ROOT/home/dot_config/git/config.tmpl" > "$spaced_git"
    run -0 git config --file "$spaced_git" --list
    [[ "$output" == *"'/tmp/my tools/gh' auth git-credential"* ]]

    # Missing gh must fail silently without command-not-found noise
    run ! bats_pipe printf 'protocol=https\nhost=github.com\n\n' \| \
        env GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$linux_git" GIT_TERMINAL_PROMPT=0 PATH=/usr/bin:/bin \
        git credential fill
    [[ "$output" != *'command not found'* ]]
    [[ "$output" != *'not found'* ]]
}

@test "Brewfile keeps macbook-air-m2 exclusions, includes full apps on Mac Studio M5, and omits broken entries" {
    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","chezmoi":{"os":"darwin"}}' \
        execute-template --file -- "$ROOT/home/dot_config/homebrew/Brewfile.tmpl"
    [[ "$output" != *'cask "visual-studio-code"'* ]]
    [[ "$output" == *'brew "mise"'* ]]
    [[ "$output" != *'cask "chromedriver"'* ]]
    [[ "$output" != *'openssl@3", link: true'* ]]
    [[ "$output" != *'1559269364'* ]]

    run -0 chezmoi --source "$ROOT" --config "$CHEZMOI_CFG" --refresh-externals=never \
        --override-data '{"hostname":"mac-studio-m5","owner":"personal","chezmoi":{"os":"darwin"}}' \
        execute-template --file -- "$ROOT/home/dot_config/homebrew/Brewfile.tmpl"
    [[ "$output" == *'cask "visual-studio-code"'* ]]
    [[ "$output" == *'cask "iterm2"'* ]]
    [[ "$output" == *'brew "r"'* ]]
    [[ "$output" == *'brew "mise"'* ]]
    [[ "$output" == *'brew "openssl@3"'* ]]
    [[ "$output" != *'cask "chromedriver"'* ]]
    [[ "$output" != *'openssl@3", link: true'* ]]
    [[ "$output" != *'1559269364'* ]]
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
        chezmoi --source "$ROOT" --config "$DARWIN_STUDIO_CFG" --refresh-externals=never \
            --override-data '{"shell":"zsh","chezmoi":{"os":"darwin","arch":"arm64"}}' \
            execute-template --file -- "$ROOT/home/dot_${f}.tmpl" > "$zdot/.$f"
    done

    grep -Fq '"/opt/homebrew/bin/brew" shellenv zsh' "$zdot/.zprofile"
    grep -Fq '/Applications/Visual Studio Code.app/Contents/Resources/app/bin' "$zdot/.zprofile"

    # Override tool paths to nonexistent locations so the "without optional tools" check
    # does not invoke real host /opt/homebrew/bin/* binaries on macOS dev machines.
    local missing="$BATS_TEST_TMPDIR/missing"
    for f in zprofile zshrc; do
        chezmoi --source "$ROOT" --config "$DARWIN_STUDIO_CFG" --refresh-externals=never \
            --override-data "{\"shell\":\"zsh\",\"chezmoi\":{\"os\":\"darwin\",\"arch\":\"arm64\"},\"tools\":{\"brew\":\"$missing/brew\",\"code\":\"$missing/code\",\"fzf\":\"$missing/fzf\",\"gh\":\"$missing/gh\",\"mise\":\"$missing/mise\",\"navi\":\"$missing/navi\",\"ohmyposh\":\"$missing/oh-my-posh\",\"task\":\"$missing/task\",\"zoxide\":\"$missing/zoxide\"}}" \
            execute-template --file -- "$ROOT/home/dot_${f}.tmpl" > "$zdot/.$f"
    done

    # shellcheck disable=SC2016
    run -0 --separate-stderr env -u EDITOR -u VSCODE_INJECTION -u HOMEBREW_PREFIX \
        -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME -u XDG_DATA_DIRS \
        HOME="$fake_home" ZDOTDIR="$zdot" \
        PATH=/usr/bin:/bin zsh -u -d -l -c 'printf "%s|%s|%s\n" "$EDITOR" "$XDG_CONFIG_HOME" "${XDG_DATA_DIRS:-unset}"'
    [ "$output" = "vi|$fake_home/.config|unset" ]
    [ -z "$stderr" ]

    # .zshenv must preserve an explicit sandbox XDG_CONFIG_HOME override
    # shellcheck disable=SC2016
    run -0 --separate-stderr env XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/sandbox-cfg" \
        HOME="$fake_home" ZDOTDIR="$zdot" PATH=/usr/bin:/bin \
        zsh -u -d -c 'printf "%s\n" "$XDG_CONFIG_HOME"'
    [ "$output" = "$BATS_TEST_TMPDIR/sandbox-cfg" ]
    [ -z "$stderr" ]

    run -0 --separate-stderr env -u HOMEBREW_PREFIX \
        -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
        HOME="$fake_home" ZDOTDIR="$zdot" PATH=/usr/bin:/bin \
        zsh -d -i -c 'exit 0'
    [ -z "$output" ]
    [ -z "$stderr" ]
}

@test "Linux cluster bash sets /ptmp cache default safely under set -u and omits macOS paths" {
    local profile="$BATS_TEST_TMPDIR/profile"
    local rc="$BATS_TEST_TMPDIR/rc"
    local expected_user
    expected_user="$(id -un)"
    chezmoi --source "$ROOT" --config "$LINUX_RAVEN_CFG" --refresh-externals=never \
        --override-data '{"chezmoi":{"os":"linux","arch":"amd64"}}' \
        execute-template --file -- "$ROOT/home/dot_bash_profile.tmpl" \
        > "$profile"
    chezmoi --source "$ROOT" --config "$LINUX_RAVEN_CFG" --refresh-externals=never \
        --override-data '{"chezmoi":{"os":"linux","arch":"amd64"}}' \
        execute-template --file -- "$ROOT/home/dot_bashrc.tmpl" \
        > "$rc"

    # Must not inherit macOS Homebrew/VS Code paths when rendered on macOS
    run ! grep -Eq 'Visual Studio|lmstudio|/opt/homebrew' "$profile"
    # shellcheck disable=SC2016
    grep -Fq 'trap '\''rm -rf -- "${TMPDIR:?}"'\'' EXIT HUP TERM' "$rc"
    grep -Fq 'bind '\''"\e[A": history-search-backward'\''' "$rc"

    # shellcheck disable=SC2016
    run -0 env -u XDG_CACHE_HOME -u XDG_DATA_DIRS bash --noprofile --norc -u -c 'source "$1"; printf "%s|%s\n" "$XDG_CACHE_HOME" "${XDG_DATA_DIRS:-unset}"' -- "$profile"
    [ "$output" = "/ptmp/$USER/.cache|unset" ]

    # Handles unset or empty USER under set -u without collapsing to /ptmp//.cache
    # shellcheck disable=SC2016
    run -0 env -u XDG_CACHE_HOME -u USER bash --noprofile --norc -u -c 'source "$1"; printf "%s\n" "$XDG_CACHE_HOME"' -- "$profile"
    [ "$output" = "/ptmp/$expected_user/.cache" ]
    # shellcheck disable=SC2016
    run -0 env -u XDG_CACHE_HOME USER="" bash --noprofile --norc -u -c 'source "$1"; printf "%s\n" "$XDG_CACHE_HOME"' -- "$profile"
    [ "$output" = "/ptmp/$expected_user/.cache" ]

    # Preserves explicit XDG_CACHE_HOME override
    # shellcheck disable=SC2016
    run -0 env XDG_CACHE_HOME="$BATS_TEST_TMPDIR/custom-cache" bash --noprofile --norc -u -c 'source "$1"; printf "%s\n" "$XDG_CACHE_HOME"' -- "$profile"
    [ "$output" = "$BATS_TEST_TMPDIR/custom-cache" ]

    # shellcheck disable=SC2016
    run -0 --separate-stderr bash --noprofile --norc -c 'source "$1"' -- "$rc"
    [ -z "$output" ]
    [ -z "$stderr" ]
}
