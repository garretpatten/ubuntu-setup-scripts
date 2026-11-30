#!/bin/bash
# Login-session apps: enable the auto-move-windows shell extension, pin
# each app to a fixed workspace, and generate XDG autostart entries so
# the pinned set launches at every sign-in — ghostty -> WS1, brave ->
# WS2, Grok (Brave PWA) + Grok Bot -> WS3, Obsidian -> WS4, Signal ->
# WS5; WS6 stays intentionally empty. Static workspaces (6) and
# dynamic-workspaces=false are provisioned by gnome-gsettings.sh.
#
# Known tradeoff: auto-move-windows moves every window of a pinned app to
# its workspace, including windows opened mid-session by hand. This is
# the accepted behavior; a one-shot login-launch script was rejected as
# flaky on Wayland. (GNOME's native session save/restore is hidden in
# gnome-session 50.1 and postponed upstream.)

[[ "$OSTYPE" == linux-gnu* ]] || exit 0

# shellcheck source=../../lib/gnome-session.sh
source "$(dirname "$0")/../../lib/gnome-session.sh"
gnome_session_active || exit 0

command -v gsettings >/dev/null 2>&1 || exit 0
# Tests override GNOME_BUS_SOCKET so this gate stays inside the sandbox;
# production defaults to the real per-user session bus socket.
bus_socket="${GNOME_BUS_SOCKET:-/run/user/$(id -u)/bus}"
[[ -S "$bus_socket" ]] || exit 0
gsettings list-schemas 2>/dev/null | grep -qx org.gnome.shell || exit 0

auto_move_uuid='auto-move-windows@gnome-shell-extensions.gcampax.github.com'

# Workspace pinning; the value mirrors the reference machine exactly.
# com.brave.Browser.desktop is the same WM class as brave-browser.desktop
# (kept so matching stays robust); the autostart generation below dedupes
# it to a single entry.
application_list="['com.mitchellh.ghostty.desktop:1', 'brave-browser.desktop:2', 'com.brave.Browser.desktop:2', 'brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default.desktop:3', 'grok-bot.desktop:3', 'obsidian_obsidian.desktop:4', 'signal-desktop.desktop:5']"

# Desktop-file search order; tests override the two system dirs so the
# lookup stays inside the sandbox (GNOME_BUS_SOCKET pattern).
autostart_search_dirs=(
    "$HOME/.local/share/applications"
    "${DESKTOP_APPS_SYSTEM_DIR:-/usr/share/applications}"
    "${DESKTOP_APPS_SNAP_DIR:-/var/lib/snapd/desktop/applications}"
)

# Unique source desktop files (the com.brave.Browser.desktop alias is
# deduped: same Exec binary as brave-browser.desktop, and the reference
# machine's ~/.config/autostart holds exactly these 6 generated files).
autostart_apps=(
    com.mitchellh.ghostty.desktop
    brave-browser.desktop
    brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default.desktop
    grok-bot.desktop
    obsidian_obsidian.desktop
    signal-desktop.desktop
)

autostart_dir="$HOME/.config/autostart"

# 1. Extension enablement. The gsettings append works on the first
#    provisioning run, before the running shell has rescanned extension
#    directories; gnome-extensions enable then flips the live shell once
#    the extension is visible (SKIP until then is expected).
enabled_extensions="$(gsettings get org.gnome.shell enabled-extensions 2>/dev/null)"
if [[ "$enabled_extensions" != *"'$auto_move_uuid'"* ]]; then
    if [[ -z "$enabled_extensions" || "$enabled_extensions" == '@as []' || "$enabled_extensions" == '[]' ]]; then
        new_extensions="['$auto_move_uuid']"
    else
        new_extensions="${enabled_extensions%]*}, '$auto_move_uuid']"
    fi
    gsettings set org.gnome.shell enabled-extensions "$new_extensions" ||
        echo 'WARN: failed to append auto-move-windows to enabled-extensions' >&2
fi

if command -v gnome-extensions >/dev/null 2>&1; then
    if gnome-extensions list 2>/dev/null | grep -qx "$auto_move_uuid"; then
        gnome-extensions enable "$auto_move_uuid" ||
            echo "WARN: could not enable $auto_move_uuid (shell restart needed?)" >&2
    else
        echo "SKIP: extension not installed: $auto_move_uuid" >&2
    fi
fi

# 2. Workspace pinning. The schema ships with the gnome-shell-extensions
#    package; skip loudly rather than failing the run when absent.
if gsettings list-schemas 2>/dev/null | grep -qx org.gnome.shell.extensions.auto-move-windows; then
    gsettings set org.gnome.shell.extensions.auto-move-windows application-list "$application_list" ||
        echo 'WARN: failed to set auto-move-windows application-list' >&2
else
    echo 'SKIP: auto-move-windows schema not installed; workspace pinning not applied' >&2
fi

# 3. Autostart entries: copy each resolved desktop file with field codes
#    stripped and X-GNOME-Autostart-enabled appended, keeping the
#    original basenames and no marker comments.

resolve_app_desktop() {
    local app="$1" dir
    for dir in "${autostart_search_dirs[@]}"; do
        if [[ -f "$dir/$app" ]]; then
            printf '%s\n' "$dir/$app"
            return 0
        fi
    done
    return 1
}

# The first Exec= line of the file is the main [Desktop Entry] one (the
# spec puts [Desktop Entry] first); later ones belong to actions.
main_exec_of() {
    sed -n 's/^Exec=//p' "$1" | head -n1
}

# The desktop-entry spec forbids field codes in autostart Exec lines;
# originals carry them (plus a lone '--' separator once they are gone).
transform_autostart_exec() {
    sed -E \
        -e '/^Exec=/s/(^|[[:space:]])%[UuFf]//g' \
        -e '/^Exec=/s/[[:space:]]+$//' \
        -e '/^Exec=/s/[[:space:]]--$//' \
        "$1"
}

strip_field_codes() {
    printf 'Exec=%s\n' "$1" | transform_autostart_exec - | sed 's/^Exec=//'
}

mkdir -p "$autostart_dir"

# Resolve every source first so the cleanup below can match stale entries
# by their normalized main Exec against the pinned binaries.
resolved_apps=()
resolved_sources=()
normalized_execs=()
for app in "${autostart_apps[@]}"; do
    if src="$(resolve_app_desktop "$app")"; then
        resolved_apps+=("$app")
        resolved_sources+=("$src")
        normalized_execs+=("$(strip_field_codes "$(main_exec_of "$src")")")
    else
        echo "SKIP: no desktop file found for $app" >&2
    fi
done

# Re-run cleanup: drop previously generated entries (any basename) whose
# main Exec resolves to one of the pinned apps, so renamed or stale files
# are gone before the regeneration below.
for entry in "$autostart_dir"/*.desktop; do
    [[ -f "$entry" ]] || continue
    entry_exec="$(strip_field_codes "$(main_exec_of "$entry")")"
    for known_exec in "${normalized_execs[@]}"; do
        if [[ -n "$known_exec" && "$entry_exec" == "$known_exec" ]]; then
            rm -f "$entry"
            break
        fi
    done
done

for i in "${!resolved_apps[@]}"; do
    dest="$autostart_dir/${resolved_apps[$i]}"
    transform_autostart_exec "${resolved_sources[$i]}" >"$dest"
    # Blank-line separator + key, byte-identical to the reference machine.
    printf '\nX-GNOME-Autostart-enabled=true\n' >>"$dest"
done
