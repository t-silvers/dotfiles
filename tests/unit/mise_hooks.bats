#!/usr/bin/env bats

bats_require_minimum_version 1.11.0

setup_file() {
    export ROOT MISE_CONFIG HOOKS_SRC PYTHON_BIN DUMMY_PLUGIN
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    MISE_CONFIG="$ROOT/home/dot_config/mise/config.toml"
    HOOKS_SRC="$ROOT/home/dot_config/mise/hooks"
    PYTHON_BIN="$(mise which python 2> /dev/null || command -v python3)"

    DUMMY_PLUGIN="$BATS_FILE_TMPDIR/dummy-plugin"
    mkdir -p "$DUMMY_PLUGIN/bin"
    cat > "$DUMMY_PLUGIN/bin/list-all" <<'EOF'
#!/usr/bin/env bash
echo 1.0.0
EOF
    cat > "$DUMMY_PLUGIN/bin/install" <<'EOF'
#!/usr/bin/env bash
mkdir -p "$ASDF_INSTALL_PATH/bin"
EOF
    chmod +x "$DUMMY_PLUGIN/bin/list-all" "$DUMMY_PLUGIN/bin/install"
}

setup() {
    export HOME="$BATS_TEST_TMPDIR/home"
    export XDG_CONFIG_HOME="$HOME/.config"
    export XDG_DATA_HOME="$BATS_TEST_TMPDIR/data"
    export XDG_CACHE_HOME="$BATS_TEST_TMPDIR/cache"
    export MISE_CONFIG_DIR="$BATS_TEST_TMPDIR/mise/config"
    export MISE_DATA_DIR="$BATS_TEST_TMPDIR/mise/data"
    export MISE_CACHE_DIR="$BATS_TEST_TMPDIR/mise/cache"
    export MISE_STATE_DIR="$BATS_TEST_TMPDIR/mise/state"
    export MISE_CEILING_PATHS="$BATS_TEST_TMPDIR"
    export MISE_GLOBAL_CONFIG_FILE="$MISE_CONFIG_DIR/config.toml"

    unset MISE_ENV MISE_OVERRIDE_CONFIG_FILENAMES OPENGREP_RULES OPENGREP_RULES_DIR
    unset OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY OSV_OFFLINE_ECOSYSTEMS

    mkdir -p "$HOME" "$XDG_CONFIG_HOME/mise/hooks" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" \
        "$MISE_CONFIG_DIR" "$MISE_DATA_DIR" "$MISE_CACHE_DIR" "$MISE_STATE_DIR"
}

write_mise_hook_config() {
    "$PYTHON_BIN" - "$MISE_CONFIG" "$MISE_GLOBAL_CONFIG_FILE" <<'PY'
import json, sys, tomllib
from pathlib import Path

cfg = tomllib.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
lines = [
    "[tools]",
    f'dummy-og = {{ version = "1.0.0", postinstall = {json.dumps(cfg["tools"]["opengrep"]["postinstall"])} }}',
    f'dummy-osv = {{ version = "1.0.0", postinstall = {json.dumps(cfg["tools"]["osv-scanner"]["postinstall"])} }}',
    "",
    "[env]",
    f'OPENGREP_RULES = {json.dumps(cfg["env"]["OPENGREP_RULES"])}',
    f'OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY = {json.dumps(cfg["env"]["OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY"])}',
]
Path(sys.argv[2]).write_text("\n".join(lines) + "\n", encoding="utf-8")
PY
}

stub_curl() {
    local bin="$BATS_TEST_TMPDIR/bin"
    export CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
    mkdir -p "$bin"
    cat > "$bin/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$CURL_LOG"
out="" cond=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -z) cond="$2"; shift 2 ;;
        *) shift ;;
    esac
done
if [ "${CURL_FAIL:-0}" = 1 ]; then
    printf 'partial' > "$out"
    exit 22
fi
[ -n "$cond" ] && exit 0
printf 'PK\005\006fixture-zip\n' > "$out"
EOF
    chmod +x "$bin/curl"
    export PATH="$bin:$PATH"
}

create_rule_repo() {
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

setup_local_rule_remotes() {
    export TOB_REPO="$BATS_TEST_TMPDIR/tob-repo"
    export OG_REPO="$BATS_TEST_TMPDIR/og-repo"
    export GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/gitconfig"

    create_rule_repo "$TOB_REPO"
    create_rule_repo "$OG_REPO"

    cat > "$GIT_CONFIG_GLOBAL" <<EOF
[url "file://$TOB_REPO"]
    insteadOf = https://github.com/trailofbits/semgrep-rules.git
[url "file://$OG_REPO"]
    insteadOf = https://github.com/opengrep/opengrep-rules.git
EOF
}

@test "mise fires per-tool postinstall hooks with rendered XDG env" {
    local calls="$BATS_TEST_TMPDIR/hook-calls"
    for hook in sync-opengrep-rules.sh sync-osv-db.sh; do
        cat > "$XDG_CONFIG_HOME/mise/hooks/$hook" <<EOF
#!/usr/bin/env bash
printf '%s|%s|%s\n' "$hook" "\${OPENGREP_RULES:-}" "\${OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY:-}" >> "$calls"
EOF
        chmod +x "$XDG_CONFIG_HOME/mise/hooks/$hook"
    done
    write_mise_hook_config

    cd "$BATS_TEST_TMPDIR"
    mise trust "$MISE_GLOBAL_CONFIG_FILE"
    mise plugin link dummy-og "$DUMMY_PLUGIN"
    mise plugin link dummy-osv "$DUMMY_PLUGIN"
    run -0 mise install dummy-og dummy-osv

    grep -Fxq "sync-opengrep-rules.sh|$XDG_DATA_HOME/opengrep-rules|$XDG_CACHE_HOME/osv-scanner" "$calls"
    grep -Fxq "sync-osv-db.sh|$XDG_DATA_HOME/opengrep-rules|$XDG_CACHE_HOME/osv-scanner" "$calls"
}

@test "sync-osv-db.sh downloads archive and preserves it on conditional 304 refresh" {
    stub_curl
    export OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY="$XDG_CACHE_HOME/osv-scanner"
    export OSV_OFFLINE_ECOSYSTEMS="PyPI"
    local archive="$OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY/osv-scalibr/PyPI/all.zip"

    run -0 "$HOOKS_SRC/executable_sync-osv-db.sh"
    [ -s "$archive" ]
    grep -Fq 'https://osv-vulnerabilities.storage.googleapis.com/PyPI/all.zip' "$CURL_LOG"

    : > "$CURL_LOG"
    run -0 "$HOOKS_SRC/executable_sync-osv-db.sh"
    grep -Fq -- "-z $archive" "$CURL_LOG"
    grep -Fq 'fixture-zip' "$archive"
    [ -z "$(find "$OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY" -name '.all.zip.*')" ]
}

@test "sync-osv-db.sh preserves existing archive and cleans temp file on failure" {
    stub_curl
    export OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY="$XDG_CACHE_HOME/osv-scanner"
    export OSV_OFFLINE_ECOSYSTEMS="PyPI"
    local archive="$OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY/osv-scalibr/PyPI/all.zip"

    run -0 "$HOOKS_SRC/executable_sync-osv-db.sh"
    CURL_FAIL=1 run -22 "$HOOKS_SRC/executable_sync-osv-db.sh"

    grep -Fq 'fixture-zip' "$archive"
    [ -z "$(find "$OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY" -name '.all.zip.*')" ]
}

@test "sync-opengrep-rules.sh stages curated YAML rules and excludes non-rule files" {
    setup_local_rule_remotes

    run -0 "$HOOKS_SRC/executable_sync-opengrep-rules.sh"

    for pack in trailofbits opengrep-rules; do
        local dir="$XDG_DATA_HOME/opengrep-rules/$pack"
        [ -f "$dir/python/ok.yaml" ]
        [ -f "$dir/python/old.yml" ]
        [ ! -e "$dir/.pre-commit-config.yaml" ]
        [ ! -e "$dir/python/ok.py" ]
        [ ! -e "$dir/apex" ]
        [ ! -e "$dir/.git" ]
    done
}

@test "sync-opengrep-rules.sh updates changed rules and drops deleted ones on re-sync" {
    setup_local_rule_remotes
    run -0 "$HOOKS_SRC/executable_sync-opengrep-rules.sh"

    printf 'rules:\n  - id: v2-rule\n' > "$TOB_REPO/python/ok.yaml"
    rm "$TOB_REPO/python/old.yml"
    git -C "$TOB_REPO" add -A
    git -C "$TOB_REPO" commit -q -m update

    run -0 "$HOOKS_SRC/executable_sync-opengrep-rules.sh"

    grep -Fq 'v2-rule' "$XDG_DATA_HOME/opengrep-rules/trailofbits/python/ok.yaml"
    [ ! -e "$XDG_DATA_HOME/opengrep-rules/trailofbits/python/old.yml" ]
    [ -z "$(find "$XDG_DATA_HOME/opengrep-rules" -maxdepth 1 \( -name '.staging.*' -o -name '.prev-*' \))" ]
}

@test "sync-opengrep-rules.sh preserves existing packs and cleans staging on fetch failure" {
    setup_local_rule_remotes
    run -0 "$HOOKS_SRC/executable_sync-opengrep-rules.sh"

    rm -rf "$TOB_REPO"
    run ! "$HOOKS_SRC/executable_sync-opengrep-rules.sh"

    grep -Fq 'v1-rule' "$XDG_DATA_HOME/opengrep-rules/trailofbits/python/ok.yaml"
    grep -Fq 'v1-rule' "$XDG_DATA_HOME/opengrep-rules/opengrep-rules/python/ok.yaml"
    [ -z "$(find "$XDG_DATA_HOME/opengrep-rules" -maxdepth 1 \( -name '.staging.*' -o -name '.prev-*' \))" ]
}
