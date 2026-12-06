#!/bin/bash

# Weekly backup-manager run for the home server: mount the labeled external
# drive 15 minutes ahead, then run all enabled services and upload export
# archives to Proton Drive. Cron strings bake in from .server-extras
# (BACKUP_CRON_UTC, BACKUP_MOUNT_CRON_UTC). backup-manager itself is cloned
# into ~/Projects by dev/projects.sh before config/server runs. The crontab
# sets USER because Debian cron only guarantees LOGNAME/HOME/SHELL, and
# backup-manager probes /media/$USER/<label> to find the mounted drive.

command -v crontab >/dev/null 2>&1 || exit 0

BACKUP_CRON_UTC="${BACKUP_CRON_UTC:-0 18 * * 0}"
BACKUP_MOUNT_CRON_UTC="${BACKUP_MOUNT_CRON_UTC:-45 17 * * 0}"
if [[ -f "$HOME/.server-extras" ]]; then
    # shellcheck source=/dev/null
    . "$HOME/.server-extras"
fi

# Idempotent mount-check script for the cron pre-step: no-ops when the
# drive is already mounted, fails loudly (with a log entry) when the
# labeled device is not attached.
ensure_script="$HOME/.local/bin/ensure-t7-shield-mounted.sh"
if [[ ! -f "$ensure_script" ]]; then
    mkdir -p "$HOME/.local/bin"
    cat >"$ensure_script" <<'EOF'
#!/usr/bin/env bash
# Ensure the T7 Shield backup drive is mounted. Idempotent: exits 0 without
# action when already mounted. Runs headlessly via the passwordless sudo
# mount/umount rule installed by ubuntu-setup-scripts (config/server/
# backup-crons.sh); scheduled by cron 15 minutes before the weekly backup.
set -euo pipefail

MOUNTPOINT="/media/$(id -un)/T7 Shield"
LABEL="T7 Shield"
LOG="$HOME/.local/state/backup-mount.log"
mkdir -p "$(dirname "$LOG")"

log() { printf '[%s] %s\n' "$(date '+%F %T %z')" "$*" >>"$LOG"; }

if findmnt -rn -o TARGET "$MOUNTPOINT" >/dev/null 2>&1; then
    log "$MOUNTPOINT already mounted; nothing to do"
    exit 0
fi

if [ ! -e "/dev/disk/by-label/${LABEL// /\\x20}" ]; then
    log "Device with label \"$LABEL\" not attached; cannot mount"
    exit 1
fi

sudo -n mkdir -p "$MOUNTPOINT"
sudo -n mount -t exfat -o "uid=$(id -u),gid=$(id -g)" "LABEL=$LABEL" "$MOUNTPOINT"
log "Mounted $LABEL at $MOUNTPOINT"
EOF
    chmod +x "$ensure_script"
fi

# Passwordless mkdir/mount/umount so the cron-driven mount step works
# without a tty. Scoped to three harmless commands. Best-effort like the
# other server extras: validate a temp copy with visudo BEFORE installing,
# never touch an already-installed rule, and only warn (never abort) when
# sudo is unavailable — the crontab steps below need no sudo.
sudoers="/etc/sudoers.d/opencode-backup-mount"
sudoer_user="$(id -un)"
sudoers_tmp="$(mktemp)"
trap 'rm -f "$sudoers_tmp"' EXIT
cat >"$sudoers_tmp" <<EOF
# Passwordless mount/umount for the T7 Shield backup drive, cron-driven
# (see config/server/backup-crons.sh in ubuntu-setup-scripts).
$sudoer_user ALL=(root) NOPASSWD: /usr/bin/mkdir
$sudoer_user ALL=(root) NOPASSWD: /usr/bin/mount
$sudoer_user ALL=(root) NOPASSWD: /usr/bin/umount
EOF
if sudo test -f "$sudoers" 2>/dev/null; then
    : # already installed by a previous run
elif command -v visudo >/dev/null 2>&1 && ! sudo visudo -cf "$sudoers_tmp"; then
    echo "sudoers validation failed; refusing to install $sudoers" >&2
else
    sudo cp "$sudoers_tmp" "$sudoers"
    sudo chmod 0440 "$sudoers"
fi

# Append only missing entries: per-entry checks converge servers that
# were configured by hand (e.g. before this script existed) without
# duplicating either job.
current="$(crontab -l 2>/dev/null || true)"
block=""
if ! grep -qF 'ensure-t7-shield-mounted.sh' <<<"$current"; then
    block+="$(printf '%s\n' \
        '' \
        '# Mount the T7 Shield backup drive 15 min before the weekly backup' \
        '# (ubuntu-setup-scripts config/server/backup-crons.sh); idempotent.' \
        "$BACKUP_MOUNT_CRON_UTC $HOME/.local/bin/ensure-t7-shield-mounted.sh >> $HOME/.local/state/backup-mount.log 2>&1")"
fi
if ! grep -qF 'run-all.sh --upload-proton' <<<"$current"; then
    block+="$(printf '%s\n' \
        '' \
        '# Weekly backup-manager run: all enabled services from backups.json,' \
        '# then upload export archives to Proton Drive (config-driven).' \
        "$BACKUP_CRON_UTC cd $HOME/Projects/backup-manager && mkdir -p logs && ./run-all.sh --upload-proton >> logs/cron.log 2>&1")"
fi
if [[ -n "$block" ]]; then
    printf '%s\n%s\n' "$current" "$block" | crontab -
fi

# backup-manager probes /media/$USER/<label>; cron sets only LOGNAME.
if ! grep -Eq '^USER[[:space:]]*=' <<<"$current"; then
    current="$(crontab -l)"
    printf '%s\n%s\n' "USER = $sudoer_user" "$current" | crontab -
fi
