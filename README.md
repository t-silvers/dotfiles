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

### New Machine Bootstrap

```bash
./install.sh -g <GITHUB_USERNAME>       # install chezmoi (to ~/.local/bin) and apply
./install.sh -g <GITHUB_USERNAME> -o    # one-shot init without keeping source checkout
```

## Usage

Run `task --list` in either checkout to list all tasks and aliases. Keep `~/.local/share/chezmoi` clean—only run file-editing tasks (`format`, `stanford-krb5`) in your dev checkout.

### Develop & Verify

Working directory: **dev checkout** (`<path/to/dotfiles>`).

| Task                                         | Operation                                            |
| -------------------------------------------- | ---------------------------------------------------- |
| `task diff`                                  | Preview diff against `$HOME`                         |
| `task dry-run` (`apply:dry-run`)             | Dry-run apply without modifying `$HOME`              |
| `task render -- <path>` (`execute-template`) | Render a template to stdout                          |
| `task format`                                | Format tracked files and mise configs                |
| `task lint`                                  | Lint files, schemas, shell scripts, and mise configs |
| `task test [-- <bats-args>]`                 | Run Bats unit tests                                  |
| `task check` (`test:ci`)                     | Run `lint`, hermetic dry-run, and `test`             |
| `task stanford-krb5`                         | Refresh `home/kerberos/stanford_krb5.conf`           |

### Apply & Maintain

Working directory: **`~/.local/share/chezmoi`** or **dev checkout** (or from anywhere via `task -d ~/.local/share/chezmoi <task>`).

| Task                                                           | Operation                                                  |
| -------------------------------------------------------------- | ---------------------------------------------------------- |
| `task update-i` (`update:interactive`)                         | Pull `origin/main`, preview diff, and prompt to apply      |
| `task update`                                                  | Pull `origin/main` and prompt to apply                     |
| `task packages:status`                                         | Show macOS mise bootstrap package status                   |
| `task vscode:dump`                                             | Print installed VS Code extensions (macOS)                 |
| `task clean DATE=<YYYY-MM-DD[/HH-MM-SS]>` (`delete-snapshots`) | Delete a dated backup snapshot (requires `XDG_CACHE_HOME`) |
| `task installer GITHUB_USERNAME=<user>`                        | Generate a chezmoi bootstrap script                        |

`update` and `update-i` exclude recurring `always` scripts from status/diff checks and skip applying (and prompting) when already up to date; pass `-y` to skip confirmation or `-f` (e.g., `task -f update-i`) to force.

### Examples

Edit a file in your dev checkout, verify, push, and apply to `$HOME`:

```bash
$ cd <path/to/dotfiles>
$ # edit files (e.g., under home/)
$ task format
$ task diff
$ task check
$ git add <files> && git commit -m "<message>" && git push
$ task update-i    # pulls origin/main into ~/.local/share/chezmoi and applies to $HOME
```

Preview local changes and run full verification before pushing:

```bash
$ cd <path/to/dotfiles>
$ task diff
$ task check
```

Render a chezmoi template to inspect output:

```bash
$ cd <path/to/dotfiles>
$ task render -- home/dot_ssh/config.tmpl
```

Pull remote updates and apply on another host (including clusters without a dev checkout):

```bash
$ cd ~/.local/share/chezmoi
$ task update-i
```

Delete an old dotfile backup snapshot:

```bash
$ cd ~/.local/share/chezmoi
$ task clean DATE=2026-12-22
```

## Package Ownership

- **mise system packages** (`home/dot_config/mise/conf.d/10-macos-packages.toml`, `20-macos-extra-apps.toml`): macOS Homebrew formulae (`brew:`), casks (`brew-cask:`), taps (`[bootstrap.brew.taps]`), and Mac App Store apps (`mas:`) managed standalone via `mise bootstrap packages` without requiring the Homebrew CLI.
- **mise dev tools** (`home/dot_config/mise/config.toml`): Cross-platform developer tools and runtimes (`os = ["darwin"]` for Mac-only tools, `os = ["linux"]` for cluster-only tools).
- **VS Code extensions** (`home/.chezmoidata/vscode.toml` + `run_onchange_after_07-install-vscode-extensions.sh.tmpl`): macOS VS Code extension list synced incrementally via `code --install-extension`.
- **APM & Agent Hooks** (`home/dot_apm/apm.yml`, `home/dot_codex/hooks.json`, `home/dot_gemini/config/hooks.json`): macOS-only minimal global agent control plane and `plumb` stop hooks (install from lockfile with `fnox exec -- apm install -g`, or refresh upstream refs with `fnox exec -- apm update -g`).

## Troubleshooting

- **Template not rendering:** Managed template files in `home/` must end with `.tmpl` (partials in `home/.chezmoitemplates/` do not).
- **Update aborted due to dirty `~/.local/share/chezmoi`:** Reconcile or reset uncommitted changes in `~/.local/share/chezmoi` so it stays a clean mirror of `origin/main`.
