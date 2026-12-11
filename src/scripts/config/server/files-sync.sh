#!/bin/bash

# Weekly Files Sync for the home server: a systemd user timer runs
# ~/.local/bin/files-sync, which copies the configured Proton Drive
# folders (/my-files/Books, /my-files/Documents) down to the T7 Shield
# SSD at <drive>/Garret/<Folder> — copy-only, never deleting or
# overwriting anything on the drive (see lib/files-sync.sh for the flow).
# The default calendar is Sunday 11:00 UTC (6:00 AM ET): well before the
# 11:00 AM ET Automation Health all-clear, so a failure shows up in that
# same Sunday check with hours to fix the drive before the 17:45 UTC
# mount check and 18:00 UTC backup-manager run, and clear of the nightly
# 03:00–05:00 reboot quiet block. The calendar bakes in at provisioning
# time from FILES_SYNC_CALENDAR; the folder list and other knobs are
# runtime config in ~/.server-extras, re-read on every run.

command -v systemctl >/dev/null 2>&1 || exit 0

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/env.sh
source "$DIR/../../lib/env.sh"

FILES_SYNC_CALENDAR="${FILES_SYNC_CALENDAR:-Sun 11:00}"
server_extras="$HOME/.server-extras"
if [[ -f "$server_extras" ]]; then
    # shellcheck source=/dev/null
    . "$server_extras"
fi

# Overrides are for tests: SETUP_REPO_ROOT bakes a sandbox path into the
# launcher, the way projects-sync.sh does.
SETUP_REPO_ROOT="${SETUP_REPO_ROOT:-$PROJECT_ROOT}"

xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
units_dir="$xdg/systemd/user"
mkdir -p "$units_dir" "$HOME/.local/bin"

service="$units_dir/files-sync.service"
timer="$units_dir/files-sync.timer"
launcher="$HOME/.local/bin/files-sync"

# Write-if-missing everywhere so admin edits to the units or the
# launcher survive re-provisioning (same policy as the other timers).
# oneshot services get TimeoutStartSec=infinity by default, so a long
# first bulk copy cannot be killed mid-download.
if [[ ! -f "$service" ]]; then
    cat >"$service" <<'EOF'
[Unit]
Description=Weekly Files Sync: Proton Drive folders down to the T7 Shield SSD

[Service]
Type=oneshot
ExecStart=%h/.local/bin/files-sync
EOF
fi

if [[ ! -f "$timer" ]]; then
    cat >"$timer" <<EOF
[Unit]
Description=Weekly Files Sync (Proton Drive to T7 Shield SSD)

[Timer]
OnCalendar=$FILES_SYNC_CALENDAR
# Missed runs (machine powered off) catch up on boot, like the weekly
# maintenance timer.
Persistent=true

[Install]
WantedBy=timers.target
EOF
fi

# The launcher only locates the provisioning repo and runs its sync job;
# the logic lives in src/scripts/lib/ so fixes flow with the repo instead
# of freezing at provisioning time. ~/.server-extras is re-read on every
# run so FILES_SYNC_FOLDERS and friends apply without re-provisioning,
# like the runtime reboot guard.
if [[ ! -x "$launcher" ]]; then
    tmp="$(mktemp "${TEMP_DIR:-/tmp}/files-sync-launcher.XXXXXX")"
    # shellcheck disable=SC2016  # the runtime launcher keeps its own quoting
    cat >"$tmp" <<'EOF'
#!/bin/bash
# Managed by ubuntu-setup-scripts (config/server/files-sync.sh).
# Weekly Files Sync: copy the configured Proton Drive folders down to
# the T7 Shield SSD (copy-only; never deletes on the drive).

# Runtime knobs (FILES_SYNC_FOLDERS, FILES_SYNC_DEST_ROOT, ...) re-read
# here so ~/.server-extras edits apply without re-provisioning.
if [ -f "$HOME/.server-extras" ]; then
    # shellcheck source=/dev/null
    . "$HOME/.server-extras"
fi

SETUP_ROOT="__SETUP_REPO_ROOT__"
if [ ! -f "$SETUP_ROOT/src/scripts/lib/files-sync.sh" ]; then
    SETUP_ROOT="$HOME/Projects/ubuntu-setup-scripts"
fi

# shellcheck source=/dev/null
. "$SETUP_ROOT/src/scripts/lib/files-sync.sh"

files_sync "$@"
EOF
    sed -i "s|__SETUP_REPO_ROOT__|$SETUP_REPO_ROOT|g" "$tmp"
    install -m 755 "$tmp" "$launcher"
    rm -f "$tmp"
fi

systemctl --user daemon-reload || true
systemctl --user enable --now files-sync.timer || true
