#!/bin/bash

# Boot persistence for the OpenCode background service: a systemd user
# unit runs `opencode serve --service` — the same daemon `opencode
# service start` launches — with Restart=on-failure, and user lingering is
# enabled so the unit starts at boot without a login session. The
# scheduled opencode automations (dotfiles config/opencode/scripts/,
# recreated by provision-automations.sh) only fire while the service is
# up; without this unit the daily reboot window (reboot-window.timer)
# leaves them stopped until someone runs `opencode service start` again.
# Credentials are sourced from ~/.local_extras and persisted into
# ~/.config/opencode/service.json via `opencode service set env` — never
# printed, never committed — so the unit itself needs no environment
# plumbing and every future service start has them. The unit is written
# write-if-missing so admin edits survive re-provisioning (same policy as
# config/dotfiles-sync.sh).
#
# Self-healing: OpenCode launches, updates, and `opencode service start`
# can also fork the daemon outside the unit; the unit's next ExecStart
# then finds the daemon already registered and exits 0, leaving the unit
# inactive without its Restart=on-failure protection. The
# opencode-reconcile.timer provisioned below re-applies the reconcile
# (`opencode service stop && systemctl --user start opencode.service`)
# every 15 minutes, so such drift never outlives the next fire.

command -v systemctl >/dev/null 2>&1 || exit 0

# Test hook: OPENCODE_BIN overrides the binary baked into the unit.
if [[ -z "${OPENCODE_BIN:-}" ]]; then
    if [[ -x "$HOME/.opencode/bin/opencode" ]]; then
        OPENCODE_BIN="$HOME/.opencode/bin/opencode"
    elif command -v opencode >/dev/null 2>&1; then
        OPENCODE_BIN="$(command -v opencode)"
    else
        exit 0 # opencode is not installed on this machine
    fi
fi

xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
units_dir="$xdg/systemd/user"
mkdir -p "$units_dir"
unit="$units_dir/opencode.service"
service_json="$xdg/opencode/service.json"

# Persist credentials into service.json so the unit (like any future
# `opencode service start`) has them without a login shell. `service set
# env` stops the running service, so skip the step entirely when
# everything is already persisted. Missing variables are skipped with no
# warning at provisioning time; validation and docs cover them.
extras="$HOME/.local_extras"
if [[ -f "$extras" ]] && command -v jq >/dev/null 2>&1; then
    # shellcheck source=/dev/null
    . "$extras"
    for var in GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET \
        GITHUB_PERSONAL_ACCESS_TOKEN; do
        val="${!var:-}"
        [[ -n "$val" ]] || continue
        if ! jq -e --arg key "$var" \
            '.env[$key] != null and .env[$key] != ""' \
            "$service_json" >/dev/null 2>&1; then
            "$OPENCODE_BIN" service set env "$var" "$val" >/dev/null 2>&1 || true
        fi
    done
fi

if [[ ! -f "$unit" ]]; then
    cat >"$unit" <<EOF
[Unit]
Description=OpenCode background service (scheduled automations)

[Service]
ExecStart=$OPENCODE_BIN serve --service
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
EOF
fi

# Self-healing supervision: the timer runs the reconcile helper whenever
# the unit has drifted, so a daemon forked outside the unit never outlives
# the next fire. Helper and units are written write-if-missing like the
# unit; the helper resolves the opencode binary at runtime, so a moved or
# updated install needs no re-bake.
reconcile_bin="$HOME/.local/bin/opencode-reconcile"
reconcile_service="$units_dir/opencode-reconcile.service"
reconcile_timer="$units_dir/opencode-reconcile.timer"

if [[ ! -f "$reconcile_bin" ]]; then
    mkdir -p "${reconcile_bin%/*}"
    cat >"$reconcile_bin" <<'RECONCILE_EOF'
#!/usr/bin/env bash

# Reconcile the OpenCode background daemon into its systemd unit.
# OpenCode launches, updates, and `opencode service start` fork the
# daemon outside opencode.service; the unit's next ExecStart then finds
# the daemon already registered and exits 0, leaving the unit inactive
# without its Restart=on-failure protection. opencode-reconcile.timer
# runs this every 15 minutes, so such drift never outlives the next
# timer fire: when the unit is inactive it applies the same reconcile
# the Automation Health finding hints at — `opencode service stop &&
# systemctl --user start opencode.service`.

set -u

unit="opencode.service"

state="$(systemctl --user is-active "$unit" 2>/dev/null || true)"
case "$state" in
    "active" | "activating") exit 0 ;;
esac

bin="$HOME/.opencode/bin/opencode"
if [[ ! -x "$bin" ]]; then
    bin="$(command -v opencode)" || exit 0 # opencode is not installed
fi

# The registered daemon is the one a stop would kill; identify it from
# the service registration. A daemon younger than 5 minutes is skipped:
# a CLI auto-start racing this run, or a future `serve --service` that
# backgrounds itself, must not become a kill-and-restart loop.
pid="$(jq -r '.pid // empty' "$HOME/.local/state/opencode/service.json" 2>/dev/null || true)"
if [[ -n "$pid" && -d "/proc/$pid" ]]; then
    age="$(ps -o etimes= -p "$pid" 2>/dev/null || true)"
    age="${age//[[:space:]]/}"
    if [[ -n "$age" ]] && ((age < 300)); then
        exit 0
    fi
    # Live opencode clients would lose their sessions if the daemon
    # stopped under them; the next timer fire retries when quiet.
    if pgrep -x opencode 2>/dev/null | grep -qv -e "^${pid}\$"; then
        exit 0
    fi
elif pgrep -x opencode >/dev/null 2>&1; then
    # Stale registration: some opencode process is alive but cannot be
    # identified as the daemon, so wait instead of stopping blindly.
    exit 0
fi

"$bin" service stop >/dev/null 2>&1 || true
exec systemctl --user start "$unit"
RECONCILE_EOF
    chmod 755 "$reconcile_bin"
fi

if [[ ! -f "$reconcile_service" ]]; then
    cat >"$reconcile_service" <<EOF
[Unit]
Description=Reconcile the OpenCode daemon into opencode.service

[Service]
Type=oneshot
ExecStart=$reconcile_bin
EOF
fi

if [[ ! -f "$reconcile_timer" ]]; then
    cat >"$reconcile_timer" <<EOF
[Unit]
Description=Periodically reconcile the OpenCode daemon into opencode.service

[Timer]
OnBootSec=2min
OnUnitActiveSec=15min
AccuracySec=1min

[Install]
WantedBy=timers.target
EOF
fi

systemctl --user daemon-reload || true
if ! systemctl --user is-active --quiet opencode.service 2>/dev/null; then
    # A manually started daemon (`opencode service start`) would hold the
    # service registration; stop it so the unit owns the service.
    "$OPENCODE_BIN" service stop >/dev/null 2>&1 || true
fi
systemctl --user enable --now opencode.service || true
systemctl --user enable --now opencode-reconcile.timer || true

# Start the unit at boot without a login session.
if command -v loginctl >/dev/null 2>&1; then
    loginctl enable-linger "$(id -un)" >/dev/null 2>&1 || true
fi
