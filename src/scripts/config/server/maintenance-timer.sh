#!/bin/bash

# Weekly maintenance for an always-on server (issue #113): apt cleanup
# and a conservative docker prune. ExecStart lines carry a leading dash
# so every step is best-effort — one failure never blocks the rest, and
# a missing docker socket just logs and moves on. The prune intentionally
# omits --volumes so named data volumes are never touched. The calendar
# bakes in at provisioning time from SERVER_MAINTENANCE_CALENDAR.

command -v systemctl >/dev/null 2>&1 || exit 0

SERVER_MAINTENANCE_CALENDAR="${SERVER_MAINTENANCE_CALENDAR:-Sun 05:00}"
server_extras="$HOME/.server-extras"
if [[ -f "$server_extras" ]]; then
    # shellcheck source=/dev/null
    . "$server_extras"
fi

service="/etc/systemd/system/server-maintenance.service"
timer="/etc/systemd/system/server-maintenance.timer"

# sudo test -f keeps the read path identical to the (sudo) write path, for
# root-owned targets and for sandboxed tests.
if ! sudo test -f "$service"; then
    sudo tee "$service" >/dev/null <<'EOF'
[Unit]
Description=Weekly server maintenance: apt cleanup and docker prune (issue #113)

[Service]
Type=oneshot
ExecStart=-/usr/bin/apt-get autoremove --purge -y
ExecStart=-/usr/bin/apt-get autoclean
ExecStart=-/usr/bin/docker system prune -f
EOF
fi

if ! sudo test -f "$timer"; then
    sudo tee "$timer" >/dev/null <<EOF
[Unit]
Description=Weekly server maintenance (issue #113)

[Timer]
OnCalendar=$SERVER_MAINTENANCE_CALENDAR
Persistent=true

[Install]
WantedBy=timers.target
EOF
fi

sudo systemctl daemon-reload || true
sudo systemctl enable --now server-maintenance.timer || true
