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

systemctl --user daemon-reload || true
if ! systemctl --user is-active --quiet opencode.service 2>/dev/null; then
    # A manually started daemon (`opencode service start`) would hold the
    # service registration; stop it so the unit owns the service.
    "$OPENCODE_BIN" service stop >/dev/null 2>&1 || true
fi
systemctl --user enable --now opencode.service || true

# Start the unit at boot without a login session.
if command -v loginctl >/dev/null 2>&1; then
    loginctl enable-linger "$(id -un)" >/dev/null 2>&1 || true
fi
