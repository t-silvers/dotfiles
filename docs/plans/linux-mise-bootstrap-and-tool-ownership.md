# Follow-Up Plan: Linux `mise` Self-Bootstrap and Package Ownership Consolidation

**Status:** Scaffolded (execute in a dedicated follow-up PR after `add-m5-studio-support` merges)  
**Suggested branch:** `feat/linux-mise-bootstrap-and-tool-ownership`

## Context

`add-m5-studio-support` established a clear OS boundary for package managers:

- **macOS (`darwin`)**: Homebrew owns macOS-specific packages (casks, Mac App Store apps, VS Code extensions, macOS C libraries, and bootstrap `brew`/`mise`/`gh`), while `mise` owns cross-platform developer tools and runtimes.
- **Linux (`linux` — both sudo workstations like `logan-1`/`meerkatze` and non-sudo HPC clusters like `raven`/`viper`/`geniux`)**: Homebrew is excluded entirely; all Linux hosts converge on `dotfiles -> mise`.

Three follow-up improvements were intentionally deferred out of `add-m5-studio-support` to keep the Mac Studio M5 branch focused and low-risk.

## Workstreams

### 1. Linux `mise` Self-Bootstrap (`run_once_after_01-install-mise.sh.tmpl`)

Currently, fresh Linux hosts require `mise` to be pre-installed before `03-setup-github-auth` and `04-install-mise-tools` can bootstrap `gh` and the global toolchain.

- [ ] Add `installer = "https://mise.run"` under `[urls.mise]` in `home/.chezmoidata/urls.toml`.
- [ ] Create `home/.chezmoiscripts/run_once_after_01-install-mise.sh.tmpl`:
  - Source `utils.sh`, embed `startup/xdg`, and prepend `$HOME/.local/bin` to `PATH`.
  - Short-circuit cleanly if `{{ .tools.mise | shellQuote }}` is already on `PATH`.
  - Capture the installer before execution (`installer="$(curl -fsSL {{ .urls.mise.installer | shellQuote }})"`), fail non-zero on empty/failed download so `run_once_` state is never poisoned, and invoke with POSIX `sh -c "$installer"` (matching `mise.run`) using `MISE_INSTALL_PATH="$HOME/.local/bin/mise"` (verify it does not mutate shell rc files, and check glibc compatibility / `MISE_INSTALL_MUSL=1` on older HPC distros such as SLES 15 / RHEL 8).
- [ ] Gate the script to Linux only in `home/.chezmoiignore.tmpl` using a specific pattern (e.g., `.chezmoiscripts/*01-install-mise*` under `{{- if ne .chezmoi.os "linux" }}` — **not** `*mise*`, which would accidentally ignore `04-install-mise-tools.sh.tmpl`).
- [ ] Verify fresh-Linux execution order: `01-install-mise` → `03-setup-github-auth` (bootstraps `gh` via `mise`) → `04-install-mise-tools`.

### 2. Linux `rclone` Parity and Script Hardening

Currently, `rclone` is installed only via `Brewfile.tmpl` (macOS), while `home/.chezmoiscripts/run_onchange_after_03-setup-rclone-remotes.sh.tmpl` runs on Linux too (and runs _before_ `04-install-mise-tools.sh.tmpl`).

- [ ] Add `rclone` to `home/dot_config/mise/config.toml` (`os = ["linux"]`, or cross-platform `"latest"` per Workstream 3).
- [ ] Fix script ordering so `rclone` is installed before remotes are configured:
  - Rename `run_onchange_after_03-setup-rclone-remotes.sh.tmpl` to `run_onchange_after_05-setup-rclone-remotes.sh.tmpl` (runs after `04-install-mise-tools.sh.tmpl`; note that renaming without touching `run_once_after_05-setup-ssh-keys.sh.tmpl` avoids re-triggering the SSH `run_once_` script on existing Macs).
- [ ] Harden `run_onchange_after_05-setup-rclone-remotes.sh.tmpl`:
  - Embed `startup/xdg`, load `brew shellenv bash` when `.tools.brew` is set, and prepend `$HOME/.local/bin` + `$XDG_DATA_HOME/mise/shims` to `PATH`.
  - Capture `rclone listremotes` into a variable before `grep -Fxq` so `set -o pipefail` cannot fail on `SIGPIPE` when `grep -q` exits early.
  - Handle headless OAuth remotes (`mpimg_gdrive`, `type = "drive"`): guard interactive `rclone config create` behind `[ ! -t 0 ] || [ ! -t 1 ]` (warn and skip on non-TTY), and pass `config_is_local=false` when `.headless` is true so `rclone` does not hang trying to bind a local browser callback on `127.0.0.1:53682`.
  - Replace hand-rolled `replace "'" "'\\''" | squote` chains with chezmoi's built-in `shellQuote` (safe to trigger the one-time `run_onchange_` re-run once `rclone` is installed on Linux first).

### 3. Consolidate CLI Ownership Between Homebrew and `mise`

Today three CLIs are split by OS (`gh`, `oh-my-posh`, `rclone`): Homebrew on `darwin`, `mise` (or missing) on `linux`. Decide at PR time how far to consolidate:

| Tool         | Keep in Homebrew on macOS?     | Notes                                                                                                                                                                                                                                                                                                                                                         |
| ------------ | ------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `mise`       | **Yes (recommended)**          | Needed on macOS before `mise` tools install, and keeps `brew` as the single macOS bootstrap entrypoint.                                                                                                                                                                                                                                                       |
| `gh`         | Optional                       | Keeping in `Brewfile` avoids a `mise install gh` step on macOS; moving to `mise` gives one global version across OSes (check `git/config.tmpl` `PATH` and `home/software.json`).                                                                                                                                                                              |
| `oh-my-posh` | **Move to `mise` (candidate)** | Removes a third-party Homebrew tap (`jandedobbeleer/oh-my-posh`). **Must** update `home/.chezmoitemplates/startup/interactive` (lines 40–43 currently run `brew --prefix oh-my-posh` on `darwin` whenever `.brew` is set, which will fail once `oh-my-posh` leaves Homebrew while `brew` remains) and verify how `marcduiker.omp.json` resolves under `mise`. |
| `rclone`     | **Move to `mise` (candidate)** | Single source of truth across macOS and Linux; drop `brew "rclone"` from `Brewfile.tmpl` and `darwin-*` overrides from `home/software.json`.                                                                                                                                                                                                                  |

For any tool moved from Homebrew to `mise`:

- [ ] Remove the formula (and unused tap, if any) from `home/dot_config/homebrew/Brewfile.tmpl`.
- [ ] Drop `os = ["linux"]` (making it cross-platform) in `home/dot_config/mise/config.toml`.
- [ ] Remove the `darwin-arm64` / `darwin-amd64` absolute `/opt/homebrew/bin/...` and `/usr/local/bin/...` overrides in `home/software.json` (and update corresponding assertions in `tests/unit/dotfiles.bats`).
- [ ] Update the **Package Ownership** section in `README.md`.

## Verification & Acceptance Criteria

- [ ] `.github/scripts/lint-shell.sh` runs ShellCheck on `01-install-mise.sh.tmpl` and the updated `rclone` script under both `darwin` and `raven` (`linux`) overrides.
- [ ] Add Bats tests in `tests/unit/dotfiles.bats` and `tests/unit/safety.bats`:
  - `01-install-mise.sh.tmpl` is managed on `raven` and `logan-1`, ignored on `mac-studio-m5` / `macbook-air-m2`, skips when `mise` exists, and fails non-zero when `curl` fails.
  - Linux managed script ordering places `01-install-mise` → `03-setup-github-auth` → `04-install-mise-tools` → `05-setup-rclone-remotes`.
  - Updated `rclone` script finds `mise`-installed `rclone` and safely quotes remote names/args.
- [ ] `mise exec -- task format && mise exec -- task check` passes.
- [ ] Poisoned-`XDG_*` Bats run (`mise exec -- env XDG_CONFIG_HOME=/tmp/nonexistent-cfg ... bats tests/unit/*.bats`) passes.
- [ ] Live smoke test on a non-sudo Linux HPC host (`raven` or `geniux`) and on macOS (`macbook-air-m2` / `mac-studio-m5`).
- [ ] Remove this plan file once the follow-up PR is implemented.
