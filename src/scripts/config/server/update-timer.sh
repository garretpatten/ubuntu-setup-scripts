#!/bin/bash

# Daily full system upgrade (issue #123): unattended-upgrades only applies
# the security origins, so Ubuntu -updates bugfixes and third-party packages
# (Docker, Tailscale, Node) never auto-update. A nightly `apt-get upgrade -y`
# at SERVER_UPDATE_TIME covers every configured origin and sets
# /run/reboot-required before the 04:30 reboot window, so a kernel or libc
# upgrade reboots the same night instead of waiting for the next one.
# unattended-upgrades stays enabled as the randomized security safety net;
# DPkg::Lock::Timeout lets the two mechanisms share the dpkg lock instead of
# failing against each other. Conservative `upgrade` never removes packages —
# the weekly maintenance timer autoremoves. The calendar bakes
# SERVER_UPDATE_TIME in at provisioning time.

command -v systemctl >/dev/null 2>&1 || exit 0

SERVER_UPDATE_TIME="${SERVER_UPDATE_TIME:-00:30}"
server_extras="$HOME/.server-extras"
if [[ -f "$server_extras" ]]; then
    # shellcheck source=/dev/null
    . "$server_extras"
fi

if [[ ! "$SERVER_UPDATE_TIME" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; then
    echo "WARN: invalid SERVER_UPDATE_TIME '$SERVER_UPDATE_TIME'; using 00:30" >&2
    SERVER_UPDATE_TIME="00:30"
fi

service="/etc/systemd/system/server-update.service"
timer="/etc/systemd/system/server-update.timer"

# sudo test -f keeps the read path identical to the (sudo) write path, for
# root-owned targets and for sandboxed tests. Write-if-missing everywhere so
# admin edits to the units survive re-provisioning.
if ! sudo test -f "$service"; then
    sudo tee "$service" >/dev/null <<'EOF'
[Unit]
Description=Daily full system upgrade for the guarded reboot window (issue #123)

[Service]
Type=oneshot
ExecStart=-/usr/bin/apt-get -o DPkg::Lock::Timeout=600 update
ExecStart=-/usr/bin/env DEBIAN_FRONTEND=noninteractive /usr/bin/apt-get -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade -y
EOF
fi

if ! sudo test -f "$timer"; then
    sudo tee "$timer" >/dev/null <<EOF
[Unit]
Description=Daily full system upgrade (issue #123)

[Timer]
OnCalendar=*-*-* $SERVER_UPDATE_TIME:00
# Missed runs (machine powered off) catch up on boot, like the weekly
# maintenance timer.
Persistent=true

[Install]
WantedBy=timers.target
EOF
fi

sudo systemctl daemon-reload || true
sudo systemctl enable --now server-update.timer || true
