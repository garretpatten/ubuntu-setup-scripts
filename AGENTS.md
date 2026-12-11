# Agent instructions

Ubuntu provisioning scripts under `src/scripts/`: Omarchy-style per-app install/config
scripts, orchestrated by `master.sh`, `run-install.sh`, `run-config.sh`, and
`server.sh` (Ubuntu Server one-shot). `run-install.sh` accepts `cli` (CLI-only),
`server` (CLI + server packages), or `all` (CLI + desktop/native); npm
shortcuts are `npm run install:cli`, `npm run install:server`, `npm run
install:all`, `npm run config`, `npm run server`, and `npm run all`. Dotfiles are consumed read-only via `link_dotfiles_xdg_config_dirs` in
`config/dotfiles.sh`, the `opencode`/`ghostty` hybrids, and the manifest's link and
copy entries; all resolve their source with `dotfiles_root`, which ensures a proper
clone of the dotfiles repository at `~/Projects/dotfiles` (cloned on demand from the
canonical URL). `~/.config` symlinks and home-file links/copies must point at that
clone — **never** at a nested copy of the dotfiles files inside this repository. `run-config.sh` and `master.sh` ensure the
dotfiles clone before running config. Machines converge daily by pulling:
`config/projects-sync.sh` provisions the systemd user timer whose job
(`lib/projects-sync.sh`) pulls every repo in `~/Projects` via
`system-scripts`' `git-scripts/sync-all.sh` (invoked directly — the exact
script `npm run git:sync-all` wraps), then runs the dotfiles convergence
(`lib/dotfiles-sync.sh`): pinned submodule update, relink pass, nvim
plugin restore — skipping with a notification on any local divergence —
the sync is owned here, so machines never re-provision to converge. Project
repositories are cloned into `~/Projects`
by `dev/projects.sh`, which delegates to the existing `git-scripts/clone-all.sh` from
`garretpatten/system-scripts` (bootstrapped on demand) rather than maintaining its own
repository list.

## Repository standards

[garretpatten/github-standards](https://github.com/garretpatten/github-standards) is the
**canonical source of truth** for how every `garretpatten` repository must be structured
and maintained: license, security policy, contributing, community files, README
branding, CODEOWNERS, branch protection, pull requests, signed commits, Dependabot,
dependency hygiene, secret hygiene, workflow permissions, action pinning, repository
metadata, CI and quality, and exceptions.

- **Before starting any task**, read the current standards from the source of truth
  rather than from memory or a cached copy — they change over time. The standards index
  is at <https://github.com/garretpatten/github-standards#standards-files>; fetch raw
  files from
  `https://raw.githubusercontent.com/garretpatten/github-standards/master/<standard>.md`
  (via web fetch, `curl`, or `gh api`) and read every standard relevant to the task.
- **While working**, apply the standards to every change: workflows, dependency files,
  community files, repository metadata, and commit practices must conform to the
  standards as they exist at the time of the change.
- **When you detect drift** — this repository lagging behind a standard that changed —
  bring the repository back in line as part of normal work and call it out in your
  summary. If an update would be large or ambiguous, propose it instead of applying it
  silently.
- **Before finishing**, confirm the work satisfies the
  [verification](https://github.com/garretpatten/github-standards/blob/master/verification.md)
  standard and that local checks pass.
- For a full compliance review, use the `github-audit` skill, which audits a repository
  against these standards and reports numbered findings.

## Before you finish

**Do not consider shell or workflow work complete until ShellCheck passes the same way CI does.**

From the repository root:

```bash
chmod +x scripts/check-shellcheck.sh
./scripts/check-shellcheck.sh
```

That runs `shellcheck -x` on **changed** `*.sh` / `*.bash` / `*.zsh` files vs `origin/master`
(matching [quality-checks](https://github.com/garretpatten/quality-checks)). Uses
`.shellcheckrc` (`external-sources=true`, `source-path=SCRIPTDIR`).

To lint all setup scripts locally:

```bash
shellcheck -x src/scripts/**/*.sh
# or
find src/scripts -name '*.sh' -print0 | xargs -0 shellcheck -x
```

### ShellCheck conventions

- Leaf scripts under `install/` and `config/` should be plain commands; avoid
  `source utils.sh` and wrapper functions.
- Orchestrators (`master.sh`, `*/all.sh`) source `lib/env.sh`, `lib/run.sh`, and
  `# shellcheck source=...` for any other `lib/*.sh` they use.
- Do not use `A && B || C` for conditional execution (CI reports **SC2015**). Use
  `if` / `then` / `fi` instead.
- `|| true` on a single command is fine for best-effort provisioning.

### Other CI linters

`.github/workflows/quality-checks.yaml` also runs Prettier, markdownlint, yamllint, and
shfmt on changed files in pull requests. Prettier and markdownlint are installed via
`npm ci`; yamllint is provisioned by these scripts (`packages/base.packages`) and is
also pip-installable; shfmt is not provisioned here — install the CI-pinned version
with `go install mvdan.cc/sh/v3/cmd/shfmt@v3.10.0`. Run the relevant tools when you
touch those file types:

```bash
npm ci
npx prettier --check .
npx markdownlint --ignore node_modules '**/*.md'
yamllint .
shfmt -d <changed shell files> # .sh/.bash/.zsh + shebang'd extensionless; shfmt -w fixes
```

### Unit tests

`tests/` holds [bats-core](https://github.com/bats-core/bats-core) unit tests for
`src/scripts/lib/`, the `scripts/lib/` validation helpers, and the high-risk leaf
scripts under `src/scripts/install/` and `src/scripts/config/`. Install bats locally with
`./scripts/install-bats.sh`, then run `npm run test:shell` or
`bats --recursive tests/`. Tests sandbox `HOME` and stub apt, add-apt-repository,
snap, sudo, systemctl, timeout, curl, wget, gpg, dpkg, lsb_release, and console
tools (chsh, getent, setvtrgb); they must not use the network or real credentials.

`scripts/check-shellcheck.sh` ShellChecks changed `*.sh` / `*.bash` / `*.zsh` /
`*.bats` files vs `origin/master`. The `unit-tests` job also ShellChecks every
file under `tests/` (including extensionless stubs, excluding fixtures).

### Test workflow

`.github/workflows/test-runner.yaml` runs on every PR to `master`, on pushes to
`master`, and weekly via schedule:

- `changes`: detects whether the PR touches provisioning inputs
  (`src/scripts/**`, `scripts/**`, `.gitmodules`, or the workflow itself)
- `unit-tests`: always runs — ShellCheck on `tests/`, then `bats --recursive tests/`
- `test-cli`: `run-install.sh cli` → `scripts/validate-installs-cli.sh`
- `test-server`: `server.sh` → `scripts/validate-server.sh` (server install + config + extras)
- `test-config`: `run-config.sh` → `scripts/validate-config-only.sh`
- `test-full`: `run-install.sh all` → `scripts/validate-installs.sh`
- `test-master`: `master.sh` → `scripts/validate.sh` (full installs + config)

The e2e jobs are skipped with a job-level `if:` when `changes` reports no
provisioning changes; skipped jobs report Success, so the required checks in the
CI ruleset stay satisfied, and push merges and the weekly schedule always run
the full tier.

GNOME gsettings scripts no-op without an active GNOME session; bats covers the
branching with a stubbed `gsettings`. Leaf installers under
`src/scripts/install/` and `src/scripts/config/` are covered by both the
bats suite (high-risk scripts: URL construction, download-failure handling,
install-dir logic) and the container jobs.

## Layout

| Path                                                        | Role                                                                                                                                                                   |
| ----------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/scripts/lib/env.sh`                                    | `PROJECT_ROOT`, `TEMP_DIR`                                                                                                                                             |
| `src/scripts/lib/run.sh`                                    | `run_script` helper (forwards extra args)                                                                                                                              |
| `src/scripts/lib/gnome-session.sh`                          | Skip GNOME config when not on GNOME                                                                                                                                    |
| `src/scripts/lib/zsh-login.sh`                              | `.zshrc` pass-cli guard for provisioning                                                                                                                               |
| `src/scripts/lib/dotfiles-install.sh`                       | `dotfiles_root`, clone ensure, tier linkers + hybrids                                                                                                                  |
| `src/scripts/lib/dotfiles-sync.sh`                          | Dotfiles convergence job: ff-only pull, pinned submodules, relink, Lazy restore                                                                                        |
| `src/scripts/lib/projects.sh`                               | `run_clone_all` — clone garretpatten repos via system-scripts                                                                                                          |
| `src/scripts/lib/files-sync.sh`                             | Weekly Files Sync job: copy-only Proton Drive folders → T7 Shield SSD, skipping .git folders                                                                           |
| `src/scripts/install/all.sh`                                | Full install orchestrator (`--cli`/`--server` for those tiers)                                                                                                         |
| `src/scripts/install/cli.sh`                                | Wrapper that runs `install/all.sh --cli`                                                                                                                               |
| `src/scripts/install/server.sh`                             | Wrapper that runs `install/all.sh --server`                                                                                                                            |
| `src/scripts/install/packages/*.packages`                   | Apt package lists (one per line)                                                                                                                                       |
| `src/scripts/install/packages/server.packages`              | Server tier packages (needrestart)                                                                                                                                     |
| `src/scripts/install/packages/third-party-cli.packages`     | Docker/NodeSource/Tailscale packages for CLI install                                                                                                                   |
| `src/scripts/install/packages/third-party-desktop.packages` | Brave/Bruno/Signal packages for full install                                                                                                                           |
| `src/scripts/install/apps/pass-cli.sh`                      | Proton Pass CLI binary install                                                                                                                                         |
| `src/scripts/install/apps/proton-drive-cli.sh`              | Official Proton Drive CLI binary install                                                                                                                               |
| `src/scripts/install/dev/projects.sh`                       | Clone all garretpatten repos into `~/Projects`                                                                                                                         |
| `src/scripts/lib/apt-packages.sh`                           | `install_apt_packages_from_file` helper                                                                                                                                |
| `src/scripts/install/`                                      | `packages/`, `apps/`, `dev/`, `shell/`, `post-install/`                                                                                                                |
| `src/scripts/config/<category>/`                            | Dotfiles/GNOME/system config + `all.sh`                                                                                                                                |
| `src/scripts/server.sh`                                     | Ubuntu Server one-shot (preflight + server install + config + extras)                                                                                                  |
| `src/scripts/config/server/`                                | Home-server extras: tailscale0 UFW rule, daily full-upgrade timer, guarded reboot window, maintenance timer, Watchtower, backup-manager crons, weekly files-sync timer |
| `src/scripts/config/server/opencode-gmail-mcp.sh`           | Machine-local gmail MCP server in /etc/opencode/opencode.jsonc (scheduled email automations)                                                                           |
| `src/scripts/config/server/opencode-service.sh`             | Boot-persistent OpenCode background service: systemd user unit + linger, credential persistence                                                                        |
| `src/scripts/config/system/tty-gruvbox-palette.sh`          | TTY gruvbox palette: setvtrgb map + oneshot boot unit for bare Linux consoles                                                                                          |
| `src/scripts/config/projects-sync.sh`                       | Provision the daily projects-sync launcher + systemd user timer (issue #124)                                                                                           |
| `scripts/lib/validate-installs-sections.sh`                 | Shared install validation sections                                                                                                                                     |
| `scripts/lib/validate-config-sections.sh`                   | Shared config validation sections                                                                                                                                      |
| `scripts/validate-installs-cli.sh`                          | Validate CLI-only install outcomes                                                                                                                                     |
| `scripts/validate-server.sh`                                | Validate server tier outcomes (install + config + extras)                                                                                                              |
| `scripts/validate-installs.sh`                              | Validate full install outcomes                                                                                                                                         |
| `scripts/validate-config-only.sh`                           | Validate config-only outcomes                                                                                                                                          |
| `scripts/validate-config.sh`                                | Validate config after full install/master                                                                                                                              |
| `scripts/install-bats.sh`                                   | Install bats-core 1.14.0 and helper libs into `.tools/`                                                                                                                |
| `scripts/check-shellcheck.sh`                               | ShellCheck changed `*.sh`/`*.bash`/`*.zsh`/`*.bats`                                                                                                                    |
| `tests/`                                                    | bats unit tests (see Unit tests above)                                                                                                                                 |

## Commits

Only commit when the user asks. Do not commit secrets.

## GitHub Actions

Whenever a GitHub workflow is added, all GitHub Action pins in that workflow
should be updated to point to the full-length commit SHA of the most recent
release.
