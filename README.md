# dotfiles

Cross-platform macOS and Linux dotfiles managed with [chezmoi](https://www.chezmoi.io/) and [Task](https://taskfile.dev/).

## Workflow

Edit, lint, and test in your local development checkout, push to `origin/main`, then pull into each machine's clean chezmoi source directory (`~/.local/share/chezmoi`):

```mermaid
flowchart LR
  Dev["Local dev checkout"] -->|git push| Origin["origin/main"]
  Origin -->|"task update / update-i"| Mirror["~/.local/share/chezmoi"]
  Mirror -->|"chezmoi apply"| Home["$HOME"]
  Dev -.->|"task diff / apply:dry-run"| Home
```

Run `task --list` for available tasks.

### New Machine Bootstrap

Run from a checkout containing `install.sh` and `utils.sh` side-by-side:

```bash
./install.sh -g <GITHUB_USERNAME>              # install chezmoi (to ~/.local/bin) and apply
./install.sh -g <GITHUB_USERNAME> -b <BRANCH>  # bootstrap from a specific branch
./install.sh -g <GITHUB_USERNAME> -o           # one-shot init without keeping source checkout
```

On a brand-new Mac without Xcode Command Line Tools, `./install.sh` launches the CLT installer and exits; re-run `./install.sh` once CLT installation finishes.

### New Apple Silicon Mac Setup

Before running `./install.sh` on a fresh Mac (e.g., Mac Studio M5):

- Set the local hostname if desired (e.g., `sudo scutil --set LocalHostName mac-studio-m5`) so chezmoi records it as `.hostname` for host-specific `Brewfile.tmpl` packages and configs.
- Verify Terminal runs natively on Apple Silicon (`uname -m` outputs `arm64`).
- Sign in to the Mac App Store so `mas` entries in `Brewfile` can install.
- Have MPIIB (`silvers:mpiib`) and MPCDF (`thosi:mpcdf`) passwords ready for the macOS Login Keychain hook (`setup-keychain.sh`).

After bootstrapping completes:

- Sync global APM skills/MCPs with `fnox exec -- apm install -g` (or `apm install -g` if no secret-backed MCPs are configured).
- GitHub auth is unified through `gh` (stored in macOS Keychain on Macs, or `0600` `~/.config/gh/hosts.yml` on headless Linux), automatically feeding `git` HTTPS credentials, `mise`, and `apm`. If `gh auth login` prompts to configure Git credentials, answering `n` keeps the chezmoi-managed `~/.config/git/config` clean. If you also want `git@github.com:` SSH remotes or SSH commit signing on a machine, generate `~/.ssh/id_ed25519_github` (`ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519_github`) and add the `.pub` key at `https://github.com/settings/ssh/new`.
- If bootstrapped off the institute network/VPN, upload the generated cluster SSH keys once connected (`ssh-copy-id -i ~/.ssh/id_rsa_mpimg.pub <host>` and `ssh-copy-id -i ~/.ssh/id_rsa_mpiib.pub <host>`).
- Optional manual steps: install Notion Web Clipper for Safari from `notion.com/web-clipper` (removed from the Mac App Store), install Rosetta 2 if running `x86_64` binaries or containers inside Linux guests in Colima/Tart (`softwareupdate --install-rosetta`), and place machine-local shell overrides in `~/.zshrc.local`.

## Package Ownership

- **Homebrew** (`home/dot_config/homebrew/Brewfile.tmpl`): macOS-only system packages, casks, Mac App Store apps, VS Code extensions, and bootstrap `brew`/`gh`/`mise`.
- **mise** (`home/dot_config/mise/config.toml`): Cross-platform developer tools and runtimes (`os = ["darwin"]` for Mac-only tools, `os = ["linux"]` for cluster-only tools).
- **APM & Agent Hooks** (`home/dot_apm/apm.yml`, `home/dot_codex/hooks.json`, `home/dot_gemini/config/hooks.json`): macOS-only minimal global agent control plane and `plumb` stop hooks (install with `fnox exec -- apm install -g`, or refresh upstream refs with `fnox exec -- apm update -g`).

## Troubleshooting

- **Template not rendering:** Managed template files in `home/` must end with `.tmpl` (partials in `home/.chezmoitemplates/` do not).
- **Update aborted due to dirty `~/.local/share/chezmoi`:** Reconcile or reset uncommitted changes in `~/.local/share/chezmoi` so it stays a clean mirror of `origin/main`.
- **Conflicting XDG environment detected:** Managed dotfiles always deploy to `~/.config` and `~/.local/{share,state}`. If an external profile pre-sets `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, or `XDG_STATE_HOME` elsewhere, unset those variables before running setup (`XDG_CACHE_HOME` remains freely overridable).
