# Ubuntu setup scripts

[![License: MIT](https://img.shields.io/github/license/garretpatten/ubuntu-setup-scripts?style=flat-square)](./LICENSE)
[![CI](https://img.shields.io/github/actions/workflow/status/garretpatten/ubuntu-setup-scripts/test-runner.yaml?branch=master&label=Ubuntu%20CI&logo=github&style=flat-square)](https://github.com/garretpatten/ubuntu-setup-scripts/actions/workflows/test-runner.yaml)
[![Platform: Ubuntu](https://img.shields.io/badge/platform-Ubuntu-E95420?style=flat-square&logo=ubuntu&logoColor=white)](https://ubuntu.com)

Provisioning for a personal Ubuntu desktop: install scripts under
`src/scripts/install/`, dotfiles and system config under `src/scripts/config/`,
orchestrated by `master.sh`.

```bash
npm run all             # install + config
npm run install:cli     # CLI-only install
npm run install:all     # full install (CLI + desktop/native)
npm run config          # config only (ensures the dotfiles clone is present)
```

Direct bash equivalents (from `src/scripts/`):

```bash
bash master.sh          # install + config
bash run-install.sh cli # CLI-only install
bash run-install.sh all # full install (default)
bash run-config.sh      # config only
```

CI runs six jobs on `ubuntu-latest`:

- `changes`: path detection — do `src/scripts/**`, `scripts/**`, `.gitmodules`, or
  the workflow itself change?
- `unit-tests`: ShellCheck on `tests/`, then `bats --recursive tests/`
- `test-cli`: `run-install.sh cli` → `validate-installs-cli.sh`
- `test-config`: `run-config.sh` → `validate-config-only.sh`
- `test-full`: `run-install.sh all` → `validate-installs.sh`
- `test-master`: `master.sh` → `validate.sh` (full installs + config)

The four provisioning jobs are skipped on PRs that change no provisioning
inputs; push merges to `master` and a weekly schedule always run the full tier.

Each validation script confirms the expected binaries/packages and config outcomes
for that run mode. See [Testing](#testing) for the unit vs. container-integration
split.

## Package manager preference

Each app uses one install path:

1. **apt** when the package or vendor repo is available
2. **snap** when apt does not provide it (Zoom, OWASP ZAP, Obsidian, Steam)
3. **Upstream `.deb`, AppImage, or installer** only when neither apt nor snap applies (Etcher, Proton Pass, pass-cli, Proton Drive CLI, grok-bot, Standard Notes, opencode)

## Install layout

| Path                          | Role                                                                               |
| ----------------------------- | ---------------------------------------------------------------------------------- |
| `install/preflight/`          | apt update, essentials (git, curl, universe), timezone                             |
| `install/all.sh`              | Full install orchestrator (`--cli` for CLI-only mode)                              |
| `install/cli.sh`              | Thin wrapper that runs `install/all.sh --cli`                                      |
| `install/packages/*.packages` | One apt package per line; installed by `install/all.sh`                            |
| `install/repos/manifest`      | Third-party apt repo definitions consumed by `install/repos/setup.sh`              |
| `install/snaps.txt`           | Snap packages installed by `install/apps/snaps.sh`                                 |
| `install/apps/`               | `.deb` downloads and app-specific installers                                       |
| `install/dev/`                | NodeSource, nvm, LSP language stacks, rustup, gems, pip/npm tools, project cloning |
| `install/shell/`              | Ghostty, Meslo font, Oh My Posh                                                    |
| `install/post-install/`       | apt maintain, Docker service, tldr cache, completion banner                        |

### Validation scripts (`scripts/`)

| Script                     | Use with                                   |
| -------------------------- | ------------------------------------------ |
| `validate-installs-cli.sh` | After `run-install.sh cli`                 |
| `validate-installs.sh`     | After `run-install.sh all` or `master.sh`  |
| `validate-config-only.sh`  | After `run-config.sh`                      |
| `validate-config.sh`       | After `master.sh` or full install + config |
| `validate.sh`              | After `master.sh` (installs + config)      |

### Package lists (`install/packages/`)

| File                           | Contents                                                                                                         |
| ------------------------------ | ---------------------------------------------------------------------------------------------------------------- |
| `base.packages`                | CLI and security tools (bat, gh, jq, ripgrep, tldr/tealdeer, ufw, nmap, exiftool, age, yamllint, libfuse2t64, …) |
| `shell.packages`               | zsh, tmux, fonts, plugins                                                                                        |
| `media.packages`               | vlc, ffmpeg, gstreamer                                                                                           |
| `desktop.packages`             | GNOME Tweaks, shell extensions, extension tooling                                                                |
| `input-methods.packages`       | Cangjie/Chewing/Pinyin IME tables (desktop; input-source gsettings stay manual)                                  |
| `productivity.packages`        | LibreOffice, KeePassXC, Redshift, Flameshot                                                                      |
| `lsp.packages`                 | Mason LSP runtimes (Go, Ruby, PHP, Lua, …)                                                                       |
| `lsp-optional.packages`        | Julia (skipped when unavailable on apt)                                                                          |
| `dev.packages`                 | Python + pipx (Neovim comes from the official GitHub release)                                                    |
| `dev-optional.packages`        | python3-neovim fallback for pre-26.04 releases                                                                   |
| `fastfetch.packages`           | fastfetch (PPA)                                                                                                  |
| `third-party-cli.packages`     | Docker CE/Compose, Node.js (NodeSource), Tailscale                                                               |
| `third-party-desktop.packages` | Brave, Bruno, Signal Desktop, appindicator libs                                                                  |

### Apps (`install/apps/`)

Brave, Chrome, Signal, Proton VPN/Pass, Proton Drive CLI, Bruno, Zoom, Etcher, OWASP ZAP,
ufw-docker, Hacking git clones — each script handles its own repo or `.deb` when apt lists are
not enough. Neovim, fzf, lazygit, lazydocker, and yazi install from their official
GitHub releases (`apps/neovim.sh`, `apps/fzf.sh`, `apps/lazygit.sh`,
`apps/lazydocker.sh`, `apps/yazi.sh`). Proton Pass CLI and the official Proton Drive
CLI (pinned 0.9.0, SHA-512 verified) install vendor binaries into `/usr/local/bin`
(`apps/pass-cli.sh`, `apps/proton-drive-cli.sh`). Login is left to the user
(`sudo tailscale up`, `proton-drive auth login`); the scripts never run those
commands. fastfetch comes from a PPA, with the
official GitHub `.deb` as fallback (`apps/fastfetch.sh`) for Launchpad outages.
grok-bot installs its `.deb` straight from the vendor apt repo
(`apps/grok-bot.sh`; the app manages its own apt source list, so it is
intentionally absent from `install/repos/manifest`), Standard Notes downloads the
official AppImage into `~/AppImages` (`apps/standard-notes.sh`, needs
`libfuse2t64`), and `apps/flathub.sh` configures the flathub remote.

### Development (`install/dev/`)

Node.js (NodeSource 24.x), nvm, Docker CE + Compose, rustup, Solargraph gem, Semgrep
(pipx; PEP 668 blocks `pip3 install --user` on 24.04+), Vue CLI, Cursor Agent CLI,
opencode CLI (`~/.opencode/bin`, PATH wired by the dotfiles `.zshrc`), and
project cloning (`dev/projects.sh`): every non-archived
[garretpatten](https://github.com/garretpatten) repository — `dotfiles`,
`wallpapers`, the other setup-script repos, … — is cloned into `~/Projects`
by delegating to [`git-scripts/clone-all.sh`](https://github.com/garretpatten/system-scripts)
(bootstrapped on demand), skipping what already exists. `GITHUB_TOKEN` (when
exported) unlocks private repositories.

The opencode config in [dotfiles](https://github.com/garretpatten/dotfiles) uses
Google's official remote Google Workspace MCP servers (Calendar, People, Tasks); their
per-machine OAuth client credentials and `opencode mcp auth` sign-in are set up
manually, so no local server checkout is provisioned.

### Preflight & post-install

- apt update/upgrade, essentials, universe, timezone (Los Angeles)
- Docker and Tailscale (`tailscaled`) services enabled; UFW rules in `config/security/` (LocalSend, Docker DNS, ufw-docker)

## Explicitly not installed

These are **not** provisioned by this repo (remove from old notes or other dotfiles if you still expect them):

| Removed / never included                    | Notes                                                                                                                                         |
| ------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| **Postman**                                 | Replaced by **Bruno**                                                                                                                         |
| **Sourcegraph CLI (`sg`)**                  | Removed; use Bruno or other tooling (remove stale `/usr/local/bin/sg` by hand)                                                                |
| **Spotify**                                 | Not provisioned; install manually if needed                                                                                                   |
| GNOME apps via random snaps                 | Not provisioned (Firefox stays the Ubuntu default snap)                                                                                       |
| Full IDE bundles (VS Code, JetBrains, etc.) | Dotfiles may reference extensions; install editors separately                                                                                 |
| 1Password, Bitwarden, etc.                  | Use Proton Pass / KeePassXC paths above                                                                                                       |
| `favorite-apps` gsettings                   | Machine-specific PWA/desktop IDs; set favorites manually                                                                                      |
| grok-bot Python runtime                     | pip `--user` deps under `~/.grokbot` are grok-bot-managed; never provisioned (same for `~/.config/age`, GPG keys, `~/.ssh`, browser profiles) |
| Chinese IME input sources                   | IME packages are provisioned; `input-sources` gsettings stay manual (reference keeps `xkb us`)                                                |

## Configuration (`src/scripts/config/`)

Dotfiles live once, as a standalone clone at `~/Projects/dotfiles`. `config/dotfiles.sh`
symlinks each state-free `config/<app>/` tree under `~/.config/` (including `zsh/` for
OS-specific shell snippets), applies the `opencode`/`ghostty` hybrids (runtime state and
per-OS entry files never whole-dir link), and links shell home files (`.zshrc`,
`.zshenv`, `.vimrc`) — all from that clone, never from a nested copy inside this
repository. It also copies VS Code settings, the reference wallpaper, and
package-supply-chain cooldowns (`~/.bundle/config`; `.npmrc` and `~/.cargo/config.toml`
link into the clone), and covers Neovim, btop,
fastfetch, Kitty/Alacritty/Ghostty, Git (signed commits, `gh` credential helper,
githooks), GNOME gsettings — skipped in CI without a GNOME session; every call is
guarded so missing schemas/keys log a loud skip instead of failing silently —
with 6 static workspaces switched with `Ctrl+1`–`Ctrl+6`, break reminders, power
and night-light settings, the reference shell-extension set (user-theme,
drive-menu, ding, tiling-assistant, blur-my-shell, ubuntu-appindicators; Ubuntu
dock disabled; blur-my-shell installs from its GitHub release because apt does
not carry it), and `~/.config/user-dirs.dirs` pins that keep Music/Public/Templates
from regenerating. UFW defaults and rules (LocalSend, Docker DNS, ufw-docker)
and the home directory layout round it out.

## Testing

Tests come in two layers:

- **Unit tests** (`tests/`, [bats-core](https://github.com/bats-core/bats-core)): fast checks for the sourced helpers in `src/scripts/lib/` and `scripts/check-shellcheck.sh`. Each test runs in a `mktemp -d` sandbox with `HOME` pointed into it and fake `apt-get`/`sudo`/`curl`/`npm` binaries from `tests/stubs/` (or a per-test `$SANDBOX/bin`). There is no network access and no real apt, snap, or sudo.
- **Container integration** (`test-cli`, `test-config`, `test-full`, `test-master` in `.github/workflows/test-runner.yaml`): the full provisioning run plus `scripts/validate*.sh` gates. That is the coverage for leaf installers under `src/scripts/install/` and `src/scripts/config/`.

Run the unit tests locally:

```bash
./scripts/install-bats.sh   # once per clone; installs bats 1.14.0 into .tools/
npm run test:shell          # or: bats --recursive tests/
```

`install-bats.sh` writes bats-core, bats-support, bats-assert, and bats-file under `.tools/` (gitignored). If you already have bats and the libraries installed (Homebrew, a distro package, or `~/.local`), you can skip the installer and run `npm run test:shell` or `bats --recursive tests/`.

`tests/helpers/setup.bash` looks for the helper libraries in `$BATS_LIB_PATH`, `.tools/`, `/usr/lib`, `/usr/local/lib`, and `~/.local/lib`.

On push/PR to `master`, **Test Runner** (`.github/workflows/test-runner.yaml`) runs both layers. The `unit-tests` job ShellChecks `tests/` (including `*.bats` and extensionless stubs, which the shared quality gate does not) and then runs `bats --recursive tests/`. The e2e jobs run on push merges, weekly via schedule, and on PRs that change provisioning inputs (`src/scripts/**`, `scripts/**`, `.gitmodules`, or the workflow itself); other PRs skip them via a `changes` detection job.

Layout:

```text
tests/
├── lib/*.bats                 # src/scripts/lib/*.sh
├── scripts/check-shellcheck.bats
├── helpers/setup.bash         # sandbox, stubs, fixture git repos
├── stubs/                     # fake apt-get, sudo, curl, snap, …
└── fixtures/                  # package lists, snaps, dotfiles, shellcheck samples
```

See [AGENTS.md](AGENTS.md) for contributor conventions, ShellCheck, and CI details.
