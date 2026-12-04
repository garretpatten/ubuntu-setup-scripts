#!/bin/bash

# Guarded reboot window (issue #113): unattended-upgrades never reboots on
# its own (Automatic-Reboot keeps its "false" default). Instead a daily
# oneshot reboots at the quiet-window time only when an upgrade required
# it and no protected service is running. The runtime guard re-reads
# ~/.server-extras on every run, so SERVER_PROTECTED_UNITS and
# SERVER_BUSY_LOCKS edits apply without re-provisioning; the timer
# calendar bakes SERVER_REBOOT_TIME in at provisioning time.

command -v systemctl >/dev/null 2>&1 || exit 0

SERVER_REBOOT_TIME="${SERVER_REBOOT_TIME:-04:30}"
server_extras="$HOME/.server-extras"
if [[ -f "$server_extras" ]]; then
    # shellcheck source=/dev/null
    . "$server_extras"
fi

if [[ ! "$SERVER_REBOOT_TIME" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; then
    echo "WARN: invalid SERVER_REBOOT_TIME '$SERVER_REBOOT_TIME'; using 04:30" >&2
    SERVER_REBOOT_TIME="04:30"
fi

guard="/usr/local/sbin/server-reboot-window"
service="/etc/systemd/system/reboot-window.service"
timer="/etc/systemd/system/reboot-window.timer"

# sudo test -f (not [[ -f ]]) keeps the read path identical to the write
# path: root can read targets the invoking user cannot, and sandboxed
# tests rewrite both through the same sudo root. Write-if-missing
# everywhere so admin edits to the units or the guard survive
# re-provisioning.
if ! sudo test -f "$guard"; then
    tmp="$(mktemp "${TEMP_DIR:-/tmp}/reboot-window.XXXXXX")"
    # shellcheck disable=SC2016  # the runtime guard keeps its own quoting
    cat >"$tmp" <<'EOF'
#!/bin/bash
# Managed by ubuntu-setup-scripts (config/server/reboot-window.sh).
# Reboots only when an upgrade required it (issue #113): never unless
# /run/reboot-required exists, no SERVER_PROTECTED_UNITS unit is active,
# and no SERVER_BUSY_LOCKS path is flock-held. Otherwise the reboot
# defers to the next window. Both lists are space-separated and re-read
# from the user extras file on every run.

SERVER_PROTECTED_UNITS="${SERVER_PROTECTED_UNITS:-}"
SERVER_BUSY_LOCKS="${SERVER_BUSY_LOCKS:-}"

# shellcheck source=/dev/null
if [ -f "__SERVER_EXTRAS_FILE__" ]; then
    . "__SERVER_EXTRAS_FILE__"
fi

reboot_flag="${SERVER_REBOOT_REQUIRED_FILE:-/run/reboot-required}"
if [ ! -f "$reboot_flag" ]; then
    exit 0
fi

for unit in $SERVER_PROTECTED_UNITS; do
    if systemctl is-active --quiet "$unit"; then
        echo "reboot-window: deferring reboot, protected unit active: $unit" >&2
        exit 0
    fi
done

for lock in $SERVER_BUSY_LOCKS; do
    if [ -e "$lock" ] && ! flock -n "$lock" true 2>/dev/null; then
        echo "reboot-window: deferring reboot, busy lock held: $lock" >&2
        exit 0
    fi
done

systemctl reboot
EOF
    sed -i "s|__SERVER_EXTRAS_FILE__|$server_extras|g" "$tmp"
    sudo install -m 755 "$tmp" "$guard"
    rm -f "$tmp"
fi

if ! sudo test -f "$service"; then
    sudo tee "$service" >/dev/null <<EOF
[Unit]
Description=Guarded reboot window for unattended-upgrades (issue #113)

[Service]
Type=oneshot
ExecStart=$guard
EOF
fi

if ! sudo test -f "$timer"; then
    sudo tee "$timer" >/dev/null <<EOF
[Unit]
Description=Daily guarded reboot window (issue #113)

[Timer]
OnCalendar=*-*-* $SERVER_REBOOT_TIME:00
# Intentionally not Persistent: a reboot check must never fire right
# after boot.
Persistent=false

[Install]
WantedBy=timers.target
EOF
fi

sudo systemctl daemon-reload || true
sudo systemctl enable --now reboot-window.timer || true
