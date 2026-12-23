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
    mkdir -p "$CHEZMOI_DEST"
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

@test "macOS zsh login and interactive shells start cleanly under set -u without optional tools" {
    local zdot="$BATS_TEST_TMPDIR/zdot"
    local fake_home="$CHEZMOI_DEST"
    mkdir -p "$zdot"
    for f in zshenv zprofile zshrc; do
        chezmoi_isolated \
            --override-data '{"hostname":"macbook-air-m2","havesudo":true,"shell":"zsh","chezmoi":{"os":"darwin"}}' \
            execute-template --file -- "$ROOT/home/dot_${f}.tmpl" > "$zdot/.$f"
    done
    run ! grep -Eq 'brew (shellenv|--prefix)' "$zdot/.zprofile" "$zdot/.zshrc"

    # shellcheck disable=SC2016
    run -0 --separate-stderr env \
        -u EDITOR -u VSCODE_INJECTION -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        HOME="$fake_home" ZDOTDIR="$zdot" \
        PATH=/usr/bin:/bin zsh -u -d -l -c 'printf "%s\n" "$EDITOR"'
    [ "$output" = 'vi' ]
    [ -z "$stderr" ]

    run -0 --separate-stderr env \
        -u HISTFILE -u RIPGREP_CONFIG_PATH \
        -u XDG_CACHE_HOME -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME \
        HOME="$fake_home" ZDOTDIR="$zdot" PATH=/usr/bin:/bin \
        zsh -d -i -c 'exit 0'
    [ -z "$output" ]
    [ -z "$stderr" ]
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

@test "global mise config declares cross-platform audit scanners, postinstall hooks, and XDG env" {
    local tmpl="$BATS_TEST_TMPDIR/check-audit-mise.tmpl"
    cat > "$tmpl" <<'EOF'
{{- $cfg := include "dot_config/mise/config.toml" | fromToml -}}
{{- $og := index $cfg.tools "opengrep" -}}
{{- $osv := index $cfg.tools "osv-scanner" -}}
og_os={{ get $og "os" | default "cross-platform" }}
og_post={{ get $og "postinstall" | default "" }}
osv_os={{ get $osv "os" | default "cross-platform" }}
osv_post={{ get $osv "postinstall" | default "" }}
env_og={{ get $cfg.env "OPENGREP_RULES" | default "" }}
env_osv={{ get $cfg.env "OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY" | default "" }}
EOF

    run -0 chezmoi_isolated execute-template --file -- "$tmpl"
    [[ "$output" == *'og_os=cross-platform'* ]]
    [[ "$output" == *'og_post='*'/mise/hooks/sync-opengrep-rules.sh'* ]]
    [[ "$output" == *'osv_os=cross-platform'* ]]
    [[ "$output" == *'osv_post='*'/mise/hooks/sync-osv-db.sh'* ]]
    [[ "$output" == *'env_og={{ xdg_data_home }}/opengrep-rules'* ]]
    [[ "$output" == *'env_osv={{ xdg_cache_home }}/osv-scanner'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"macbook-air-m2","owner":"personal","havesudo":true,"chezmoi":{"os":"darwin"}}' managed
    [[ "$output" == *'.config/mise/hooks/sync-opengrep-rules.sh'* ]]
    [[ "$output" == *'.config/mise/hooks/sync-osv-db.sh'* ]]

    run -0 chezmoi_isolated --exclude=externals \
        --override-data '{"hostname":"raven","owner":"mpcdf","havesudo":false,"shell":"bash","chezmoi":{"os":"linux"}}' managed
    [[ "$output" == *'.config/mise/hooks/sync-opengrep-rules.sh'* ]]
    [[ "$output" == *'.config/mise/hooks/sync-osv-db.sh'* ]]
}
