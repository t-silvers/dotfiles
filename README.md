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

- **Homebrew** (`home/dot_config/homebrew/Brewfile.tmpl`): macOS system packages, casks, Mac App Store apps, VS Code extensions, and bootstrap `brew`/`gh`/`mise`.
- **mise** (`home/dot_config/mise/config.toml`): Cross-platform developer tools and runtimes (`os = ["darwin"]` for Mac-only tools, `os = ["linux"]` for cluster-only tools).
- **APM & Agent Hooks** (`home/dot_apm/apm.yml`, `home/dot_codex/hooks.json`, `home/dot_gemini/config/hooks.json`): macOS-only minimal global agent control plane and `plumb` stop hooks (secret-free; install/sync globally with `apm install -g`, or wrap with `fnox exec -- apm install -g` if secret-backed MCPs are added later).

## Troubleshooting

- **Template not rendering:** Managed template files in `home/` must end with `.tmpl` (partials in `home/.chezmoitemplates/` do not).
- **Update aborted due to dirty `~/.local/share/chezmoi`:** Reconcile or reset uncommitted changes in `~/.local/share/chezmoi` so it stays a clean mirror of `origin/main`.
