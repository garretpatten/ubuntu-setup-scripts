# Ubuntu setup scripts

[![License: MIT](https://img.shields.io/github/license/garretpatten/ubuntu-setup-scripts?style=flat-square)](./LICENSE)
[![CI](https://img.shields.io/github/actions/workflow/status/garretpatten/ubuntu-setup-scripts/test-runner.yaml?branch=master&label=Ubuntu%20CI&logo=github&style=flat-square)](https://github.com/garretpatten/ubuntu-setup-scripts/actions/workflows/test-runner.yaml)
[![Platform: Ubuntu](https://img.shields.io/badge/platform-Ubuntu-E95420?style=flat-square&logo=ubuntu&logoColor=white)](https://ubuntu.com)

Provisioning for a personal Ubuntu desktop or server: install scripts under
`src/scripts/install/`, dotfiles and system config under `src/scripts/config/`,
orchestrated by `master.sh` (desktop) and `server.sh` (server).

```bash
npm run all             # install + config (desktop)
npm run install:cli     # CLI-only install
npm run install:server  # Ubuntu Server install (CLI tier + server packages)
npm run install:all     # full install (CLI + desktop/native)
npm run config          # config only (ensures the dotfiles clone is present)
npm run server          # Ubuntu Server one-shot (install + config + extras)
```

Direct bash equivalents (from `src/scripts/`):

```bash
bash master.sh              # install + config (desktop)
bash run-install.sh cli     # CLI-only install
bash run-install.sh server  # Ubuntu Server install (CLI tier + server packages)
bash run-install.sh all     # full install (default)
bash run-config.sh          # config only
bash server.sh              # Ubuntu Server one-shot (install + config + extras)
```

CI runs seven jobs on `ubuntu-latest`:

- `changes`: path detection — do `src/scripts/**`, `scripts/**`, `.gitmodules`, or
  the workflow itself change?
- `unit-tests`: ShellCheck on `tests/`, then `bats --recursive tests/`
- `test-cli`: `run-install.sh cli` → `validate-installs-cli.sh`
- `test-server`: `server.sh` → `validate-server.sh` (server install + config + extras)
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
| `install/all.sh`              | Full install orchestrator (`--cli` for CLI-only, `--server` for the server tier)   |
| `install/cli.sh`              | Thin wrapper that runs `install/all.sh --cli`                                      |
| `install/server.sh`           | Thin wrapper that runs `install/all.sh --server`                                   |
| `install/packages/*.packages` | One apt package per line; installed by `install/all.sh`                            |
| `install/repos/manifest`      | Third-party apt repo definitions consumed by `install/repos/setup.sh`              |
| `install/snaps.txt`           | Snap packages installed by `install/apps/snaps.sh`                                 |
| `install/apps/`               | `.deb` downloads and app-specific installers                                       |
| `install/dev/`                | NodeSource, nvm, LSP language stacks, rustup, gems, pip/npm tools, project cloning |
| `install/shell/`              | Ghostty, Meslo font, Oh My Posh                                                    |
| `install/post-install/`       | apt maintain, Docker service, tldr cache, completion banner                        |
| `server.sh`                   | Ubuntu Server one-shot: preflight + server install + config + home-server extras   |

### Validation scripts (`scripts/`)

| Script                     | Use with                                      |
| -------------------------- | --------------------------------------------- |
| `validate-installs-cli.sh` | After `run-install.sh cli`                    |
| `validate-server.sh`       | After `server.sh` (install + config + extras) |
| `validate-installs.sh`     | After `run-install.sh all` or `master.sh`     |
| `validate-config-only.sh`  | After `run-config.sh`                         |
| `validate-config.sh`       | After `master.sh` or full install + config    |
| `validate.sh`              | After `master.sh` (installs + config)         |

### Package lists (`install/packages/`)

| File                           | Contents                                                                                                         |
| ------------------------------ | ---------------------------------------------------------------------------------------------------------------- |
| `base.packages`                | CLI and security tools (bat, gh, jq, ripgrep, tldr/tealdeer, ufw, nmap, exiftool, age, yamllint, libfuse2t64, …) |
| `shell.packages`               | zsh, tmux, fonts, plugins                                                                                        |
| `server.packages`              | Server tier: needrestart (ufw and unattended-upgrades already come from `base.packages`)                         |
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

- apt update/upgrade, essentials, universe, timezone (America/New_York)
- Docker and Tailscale (`tailscaled`) services enabled; UFW rules in `config/security/` (LocalSend, Docker DNS, ufw-docker)

## Ubuntu Server (home server)

The `server` tier targets an always-on Ubuntu Server box: the CLI install
tier plus `server.packages` (`needrestart`), the full config suite (GNOME
parts skip cleanly headless), and the home-server extras in
`config/server/` ([issue #113](https://github.com/garretpatten/ubuntu-setup-scripts/issues/113)).

```bash
npm run install:server  # or: bash src/scripts/run-install.sh server
npm run server         # or: bash src/scripts/server.sh (install + config + extras)
```

Nothing listens publicly: no openssh-server, no fail2ban. Reach the box
over Tailscale and enable Tailscale SSH manually after provisioning — the
scripts never run auth commands:

```bash
sudo tailscale up --ssh
```

### `~/.server-extras`

Optional user config, never committed (pairs with `~/.local_extras`);
sourced by the provisioning scripts and by the runtime reboot guard.
Defaults apply when the file is absent.

All server timer and cron schedules in this section and below are in
**UTC**, even though the server itself runs on Eastern time: 18:00 UTC is
1:00 PM ET in winter (EST) and 2:00 PM ET during daylight saving time
(EDT). The OpenCode scheduled automations are the exception; they use
Eastern time.

| Variable                      | Default                       | Used                                                              |
| ----------------------------- | ----------------------------- | ----------------------------------------------------------------- |
| `SERVER_UPDATE_TIME`          | `00:30`                       | daily full-upgrade timer (baked in at provisioning)               |
| `SERVER_REBOOT_TIME`          | `04:30`                       | daily reboot-window timer (baked in at provisioning)              |
| `SERVER_PROTECTED_UNITS`      | _(empty)_                     | units that defer a reboot while active (checked live)             |
| `SERVER_BUSY_LOCKS`           | _(empty)_                     | flock paths that defer a reboot while held (checked live)         |
| `SERVER_WATCHTOWER_SCHEDULE`  | `0 15 3 * * 0`                | weekly Watchtower run, Sun 03:15                                  |
| `SERVER_MAINTENANCE_CALENDAR` | `Sun 05:00`                   | weekly apt/docker maintenance                                     |
| `BACKUP_CRON_UTC`             | `0 18 * * 0`                  | weekly backup-manager run, Sun 18:00 UTC                          |
| `BACKUP_MOUNT_CRON_UTC`       | `45 17 * * 0`                 | pre-backup T7 Shield mount check, Sun 17:45 UTC (15 min earlier)  |
| `FILES_SYNC_CALENDAR`         | `Sun 11:00`                   | weekly Files Sync timer, Sun 11:00 UTC (baked in at provisioning) |
| `FILES_SYNC_FOLDERS`          | `Books Documents`             | Proton Drive folders the Files Sync copies (checked live)         |
| `FILES_SYNC_SKIP_DIRS`        | `.git node_modules .metadata` | folders the Files Sync walk never enters (checked live)           |

### Reboots and scheduled jobs

`server-update.timer` upgrades the whole system daily at
`SERVER_UPDATE_TIME` (default `00:30`): `apt-get update` plus a
non-interactive `apt-get upgrade -y` covering every configured origin —
unattended-upgrades only applies the security origins, so Ubuntu
`-updates` bugfixes and third-party packages (Docker engine, Tailscale,
Node) would otherwise never auto-update. `DPkg::Lock::Timeout` lets the
midnight run share the dpkg lock with the randomized stock apt timers,
which stay enabled as a security safety net. A kernel or libc upgrade sets
`/run/reboot-required`, so the guarded reboot window picks it up the same
night.

`unattended-upgrades` never reboots on its own (`Automatic-Reboot` stays
`false`). A daily `reboot-window` oneshot reboots only when
`/run/reboot-required` exists, no `SERVER_PROTECTED_UNITS` unit is active,
and no `SERVER_BUSY_LOCKS` path is flock-held — so scheduled non-container
jobs (backup-manager, opencode automations) are never interrupted
mid-flight; the reboot lands the next night the window is clear.

- Run scheduled non-container jobs as systemd timers with `Persistent=true`
  where possible; list their units in `SERVER_PROTECTED_UNITS`.
- Wrap cron jobs with `flock` on a `SERVER_BUSY_LOCKS` path.
- A protected job that always spans the window defers reboots forever —
  schedule it outside the 03:00–05:00 quiet block.
- Run containers with `restart: unless-stopped` so they self-resume after
  any reboot.

The OpenCode background service and its eight scheduled skill automations
(Sale Watch scan, GitHub Security Issues review, Cyber Security Morning Brief,
Weekly Market Wrap, Morning Brief, GitHub Standards Audit, Automation Health,
and Week Ahead Preview) are part of this rhythm too: the service
runs under a systemd user unit provisioned by
`config/server/opencode-service.sh`, and the automations are defined in
the dotfiles repo — schedules and behavior are documented in
[dotfiles `config/opencode/README.md`](https://github.com/garretpatten/dotfiles/tree/master/config/opencode).

Daily rhythm: `server-update` upgrades the whole system at 00:30 (the
projects sync pulls every `~/Projects` repo at 00:00, so the two jobs
start a half hour apart) and the
reboot window checks daily at 04:30. Weekly rhythm (Sundays): Watchtower
updates containers at 03:15, maintenance (`apt-get autoremove
--purge -y`, `apt-get autoclean`, `docker system prune -f` — never
`--volumes`) runs Sunday 05:00, the Files Sync pulls new Proton Drive
content down to the T7 Shield at 11:00 UTC (6:00 AM ET), and
backup-manager mounts its external drive at 17:45 UTC and runs at
18:00 UTC (12:45 and 1:00 PM ET in winter, 1:45 and 2:00 PM ET during
daylight saving time).

### backup-manager cron jobs

`config/server/backup-crons.sh` provisions the weekly backup-manager
schedule as two crontab entries (cron strings bake in from
`BACKUP_CRON_UTC` and `BACKUP_MOUNT_CRON_UTC` in `~/.server-extras`).
Both entries are UTC: 17:45 and 18:00 UTC on Sunday are 12:45 and
1:00 PM ET in winter, 1:45 and 2:00 PM ET during daylight saving time.

| Cron (default) | Command                                                        | Purpose                                                               |
| -------------- | -------------------------------------------------------------- | --------------------------------------------------------------------- |
| `45 17 * * 0`  | `~/.local/bin/ensure-t7-shield-mounted.sh`                     | mount the exfat drive labeled `T7 Shield` at `/media/$USER/T7 Shield` |
| `0 18 * * 0`   | `cd ~/Projects/backup-manager && ./run-all.sh --upload-proton` | all enabled services, then upload export archives to Proton Drive     |

The mount helper is idempotent: it no-ops when the drive is already
mounted, fails loudly (logged to `~/.local/state/backup-mount.log`) when
the labeled device is not attached, and mounts by filesystem label rather
than by device path so device letters can shift between boots. Mounting
headlessly relies on a scoped sudoers rule the script also installs
(`/etc/sudoers.d/opencode-backup-mount`: passwordless `mkdir`, `mount`,
and `umount` only). The rule is validated with `visudo` before install,
an existing rule is never rewritten, and the step is best-effort so a
headless re-run still converges the crontab; revoke the rule with
`sudo rm /etc/sudoers.d/opencode-backup-mount`.

The crontab also gets a `USER =` assignment: Debian cron only guarantees
`LOGNAME`/`HOME`/`SHELL`, while backup-manager probes
`/media/$USER/<label>` to discover the mounted drive. Entries are
appended per-entry (never duplicated), so a server configured by hand
before this script existed converges without losing its schedule.
`run-all` holds its own lock, and the 17:45–18:00 UTC Sunday slot sits
outside the 03:00–05:00 reboot quiet block, so no extra `flock` wrapping
is needed.

### Files Sync (Proton Drive → T7 Shield SSD)

`config/server/files-sync.sh` provisions a systemd **user** timer
(`~/.config/systemd/user/files-sync.{service,timer}`, default
`OnCalendar=Sun 11:00` UTC = 6:00 AM ET with `Persistent=true`) that runs
`~/.local/bin/files-sync` — a thin launcher that sources this repo's
`lib/files-sync.sh`, so job fixes flow with the repo, and re-reads
`~/.server-extras` on every run. The slot finishes hours before the
Sunday Automation Health all-clear (11:00 AM ET) and never overlaps the
12:45 PM ET mount check / 1:00 PM ET backup on the same drive.

The job is deterministic bash + jq around the official `proton-drive`
CLI — the same headless sign-in backup-manager uses
(`PROTON_DRIVE_CREDENTIALS_STORE=unsafe_file`), so one sign-in serves
both. It walks `FILES_SYNC_FOLDERS` (default `Books Documents`) under
`/my-files` recursively, builds a manifest of paths and plaintext
sizes, and compares it to `Garret/<Folder>/` on the T7 Shield by path
and size only — exFAT keeps two-second timestamps, so modification
times are useless. Missing files download in chunks of 32 remote paths
per CLI call into a staging dir **on the SSD** and rename into place
only after the size verifies, so a half-finished download is never
mistaken for a good copy and a large backlog never touches the system
disk.

Copy-only, never deletes or overwrites: a file removed from Proton
Drive by mistake survives on the SSD, and a size conflict downloads the
Proton version beside the SSD copy with a dated suffix (`name
(YYYY-MM-DD).ext`) instead of clobbering it — once, not weekly, while
the conflict keeps counting until one side is resolved by hand. A
pre-download free-space check keeps a backlog from filling the drive.
One failed chunk never blocks the rest, like backup-manager's upload
step. `~/.local/bin/files-sync --dry-run` lists what would copy
without writing state.

IDE and VCS junk folders — `.git`, `node_modules`, and `.metadata`
(Eclipse workspaces) — are never entered (configurable via
`FILES_SYNC_SKIP_DIRS` in `~/.server-extras`): each splits a single
project into hundreds or thousands of tiny folders that cost thousands
of Proton API listings per walk, for regenerable or already-preserved
content. Files already on the SSD under a skipped folder are never
touched — the walk simply stops seeing them. Each run also remounts
the drive first (best-effort): the exFAT driver can serve a lost
directory entry through a stale cache entry for as long as the mount
persists, and a fresh mount makes the size comparison see the truth
on disk.

Proton Docs and Sheets (`application/vnd.proton.*` media types) cannot
be exported by the CLI at all, so the walk counts them as
`docsSkipped` in `last-run.json` instead of failing the run on them
every week — they exist only in Proton, never on the SSD.

State: `~/.local/state/files-sync/` — `last-run.json` (outcome
`ok`/`partial`/`failed`/`skipped`, reason code, counts, bytes copied,
`lastSuccessAt`), `manifest.tsv` (this run's listing, for manual triage),
`run.log`, and the `lock` (an in-flight run makes a second fire exit
`skipped`). The Automation Health watchdog in the dotfiles repo reads
`last-run.json`: a failed run is critical, partial/skipped or any
conflict warns, the last success older than 8 days warns and 15 days is
critical, and the timer is watched like the others.

### OpenCode service and scheduled automations

The eight scheduled skill automations (Sale Watch scan, GitHub Security Issues
review, Cyber Security Morning Brief, Weekly Market Wrap, Morning Brief,
GitHub Standards Audit, Automation Health, and Week Ahead Preview) run from
the OpenCode background service on Eastern time (America/New_York);
their schedules, runner scripts, and completion guards are documented in
[dotfiles `config/opencode/README.md`](https://github.com/garretpatten/dotfiles/tree/master/config/opencode).
Two server-extras scripts keep that chain reprovisionable:

- `config/server/opencode-service.sh` provisions an `opencode.service`
  systemd **user unit** (`opencode serve --service`, `Restart=on-failure`)
  and enables user lingering, so the service — and with it every
  automation — comes back at boot without a login session; without it the
  daily reboot window leaves the automations stopped until someone runs
  `opencode service start` again. It also provisions an
  `opencode-reconcile.timer` that re-applies the Automation Health
  reconcile (`opencode service stop && systemctl --user start
opencode.service`) every 15 minutes whenever the unit has drifted, so a
  daemon forked outside the unit by an OpenCode launch, update, or
  `opencode service start` is adopted back under systemd supervision.
  Google OAuth and GitHub credentials are
  sourced from `~/.local_extras` and persisted into
  `~/.config/opencode/service.json` via `opencode service set env`
  (skipped when already present, because that command restarts the
  service); the unit itself needs no environment plumbing. Afterwards
  manage the service with `systemctl --user status|restart|stop opencode`
  rather than `opencode service …`, so the unit stays authoritative.
- `config/server/opencode-gmail-mcp.sh` writes the machine-local `gmail`
  MCP server into `/etc/opencode/opencode.jsonc` — the system config
  directory, which outranks the global config. An existing file is never
  rewritten (a file without the gmail server is reported, not merged).
  Two one-time steps remain manual and are documented in the dotfiles
  `docs/opencode/README.md`: enabling the `gmailmcp.googleapis.com` API
  in the Google Cloud project, and one `/mcps` sign-in for `gmail`.

The automations themselves live in the OpenCode service database, outside
any repository. After a rebuild, recreate them from the provisioned
machine with the dotfiles repo's
`config/opencode/scripts/provision-automations.sh` (idempotent: it
creates missing entries, replaces same-named entries whose schedule or
command drifted, and leaves everything else alone; it needs the service
up).

Watchtower never recreates an existing container: change
`SERVER_WATCHTOWER_SCHEDULE`, `docker rm watchtower`, then re-provision.
Opt individual containers out with the
`com.centurylinklabs.watchtower.enable=false` label.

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
and the home directory layout round it out. The Ubuntu Server tier appends
`config/server/` — the tailscale0 UFW rule, the daily full-upgrade timer,
the guarded reboot window, weekly maintenance, Watchtower, the
backup-manager crons, and the weekly Files Sync timer — see
[Ubuntu Server (home server)](#ubuntu-server-home-server).

### Daily projects sync

Machines converge by pulling, never by re-provisioning:
`config/projects-sync.sh` provisions a systemd user timer
(`~/.config/systemd/user/projects-sync.{service,timer}`, `OnCalendar=daily`
with `Persistent=true` so missed runs catch up on boot) that runs
`~/.local/bin/projects-sync` — a thin launcher that sources this repository's
`lib/`, so job fixes flow with the repo. The job syncs **every** repo in
`~/Projects` through system-scripts' `git-scripts/sync-all.sh` (invoked
directly — the exact script `npm run git:sync-all` wraps — so the systemd
user unit needs no nvm/npm on PATH; the directory is passed explicitly so
the timer can never block on sync-all's interactive prompt), which ensures
the system-scripts checkout on demand and fetches, pulls, and returns clean
repos to their default branch. Dirty repos and repos without `origin` are
skipped.

Then the dotfiles convergence job (`lib/dotfiles-sync.sh`) runs for what
sync-all does not do: pinned submodule updates (never `--remote`), the
`config/dotfiles.sh` relink pass (newly added apps, the opencode/ghostty
hybrids, manifest entries), and Neovim plugin restore from the repo's
`lazy-lock.json` (`nvim --headless "+Lazy! restore" +qa`). Its strict
ff-only pull keeps guarding the dotfiles clone: if it is dirty, has local
commits, or cannot fast-forward, the convergence is skipped with an
unobtrusive notification — never stash, never reset, never force — and
retries the next day. Any repo sync-all cannot update is logged and
notified but never blocks the rest; every handled outcome exits 0 so the
timer stays quiet. Logs go to
`${XDG_STATE_HOME:-~/.local/state}/projects-sync.log` (dotfiles-specific
lines to `dotfiles-sync.log`). Set `PROJECTS_SYNC_NOTIFY=0` in
`~/.local_extras` on machines that should stay silent. The sync is owned
by this repository per OS: the macOS sibling repos ship the same job as a
launchd LaunchAgent.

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
