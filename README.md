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

```bash
./install.sh -g <GITHUB_USERNAME>       # install chezmoi (to ~/.local/bin) and apply
./install.sh -g <GITHUB_USERNAME> -o    # one-shot init without keeping source checkout
```

## Package Ownership

- **mise system packages** (`home/dot_config/mise/conf.d/10-macos-packages.toml`, `20-macos-extra-apps.toml`): macOS Homebrew formulae (`brew:`), casks (`brew-cask:`), taps (`[bootstrap.brew.taps]`), and Mac App Store apps (`mas:`) managed standalone via `mise bootstrap packages` without requiring the Homebrew CLI.
- **mise dev tools** (`home/dot_config/mise/config.toml`): Cross-platform developer tools and runtimes (`os = ["darwin"]` for Mac-only tools, `os = ["linux"]` for cluster-only tools).
- **VS Code extensions** (`home/.chezmoidata/vscode.toml` + `run_onchange_after_07-install-vscode-extensions.sh.tmpl`): macOS VS Code extension list synced incrementally via `code --install-extension`.
- **APM & Agent Hooks** (`home/dot_apm/apm.yml`, `home/dot_codex/hooks.json`, `home/dot_gemini/config/hooks.json`): macOS-only minimal global agent control plane and `plumb` stop hooks (install from lockfile with `fnox exec -- apm install -g`, or refresh upstream refs with `fnox exec -- apm update -g`).

## Troubleshooting

- **Template not rendering:** Managed template files in `home/` must end with `.tmpl` (partials in `home/.chezmoitemplates/` do not).
- **Update aborted due to dirty `~/.local/share/chezmoi`:** Reconcile or reset uncommitted changes in `~/.local/share/chezmoi` so it stays a clean mirror of `origin/main`.
