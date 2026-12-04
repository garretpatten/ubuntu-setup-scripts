#!/bin/bash

# Daily pull-to-update sync for the standalone dotfiles clone (issue #108;
# end state pinned in garretpatten/dotfiles#54): a systemd user timer
# runs ~/.local/bin/dotfiles-sync, which fast-forward-only pulls
# ~/Projects/dotfiles, updates pinned submodules, re-runs the
# config/dotfiles.sh relink pass, and restores nvim plugins from the
# repo's lazy-lock.json. Any local divergence skips the run with a
# notification — machines converge by pulling the clone, never by
# re-provisioning. The scheduler is owned by this repository per OS
# (launchd LaunchAgent on the macOS sibling repos).

command -v systemctl >/dev/null 2>&1 || exit 0

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/env.sh
source "$DIR/../lib/env.sh"

# Overrides are for tests: SETUP_REPO_ROOT bakes a sandbox path into the
# launcher, the way DOTFILES_HOME/DOTFILES_REPO swap the clone.
SETUP_REPO_ROOT="${SETUP_REPO_ROOT:-$PROJECT_ROOT}"

xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
units_dir="$xdg/systemd/user"
mkdir -p "$units_dir" "$HOME/.local/bin"

service="$units_dir/dotfiles-sync.service"
timer="$units_dir/dotfiles-sync.timer"
launcher="$HOME/.local/bin/dotfiles-sync"

# Write-if-missing everywhere so admin edits to the units or the
# launcher survive re-provisioning (same policy as config/server/).
if [[ ! -f "$service" ]]; then
    cat >"$service" <<'EOF'
[Unit]
Description=Daily pull-to-update sync for the dotfiles clone (issue #108)

[Service]
Type=oneshot
ExecStart=%h/.local/bin/dotfiles-sync
EOF
fi

if [[ ! -f "$timer" ]]; then
    cat >"$timer" <<'EOF'
[Unit]
Description=Daily dotfiles clone sync (issue #108)

[Timer]
OnCalendar=daily
# Missed runs (machine powered off) catch up on boot.
Persistent=true

[Install]
WantedBy=timers.target
EOF
fi

# The launcher only locates the provisioning repo and runs its sync job;
# the logic lives in src/scripts/lib/dotfiles-sync.sh so fixes flow with
# the repo instead of freezing at provisioning time. env.sh is not
# sourced: the job needs none of it, and sourcing it would mkdir a stray
# /tmp/ubuntu-setup-$$ on every daily run.
if [[ ! -x "$launcher" ]]; then
    tmp="$(mktemp "${TEMP_DIR:-/tmp}/dotfiles-sync-launcher.XXXXXX")"
    # shellcheck disable=SC2016  # the runtime launcher keeps its own quoting
    cat >"$tmp" <<'EOF'
#!/bin/bash
# Managed by ubuntu-setup-scripts (config/dotfiles-sync.sh, issue #108).
# Daily pull-to-update sync for the standalone dotfiles clone.

SETUP_ROOT="__SETUP_REPO_ROOT__"
if [ ! -f "$SETUP_ROOT/src/scripts/lib/dotfiles-sync.sh" ]; then
    SETUP_ROOT="$HOME/Projects/ubuntu-setup-scripts"
fi

# shellcheck source=/dev/null
. "$SETUP_ROOT/src/scripts/lib/download.sh"
# shellcheck source=/dev/null
. "$SETUP_ROOT/src/scripts/lib/dotfiles-install.sh"
# shellcheck source=/dev/null
. "$SETUP_ROOT/src/scripts/lib/dotfiles-sync.sh"

dotfiles_sync "$SETUP_ROOT/src/scripts/config/dotfiles.manifest"
EOF
    sed -i "s|__SETUP_REPO_ROOT__|$SETUP_REPO_ROOT|g" "$tmp"
    install -m 755 "$tmp" "$launcher"
    rm -f "$tmp"
fi

systemctl --user daemon-reload || true
systemctl --user enable --now dotfiles-sync.timer || true
