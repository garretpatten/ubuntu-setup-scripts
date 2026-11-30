#!/bin/bash

[[ "$OSTYPE" == linux-gnu* ]] || exit 0

# shellcheck source=../../lib/gnome-session.sh
source "$(dirname "$0")/../../lib/gnome-session.sh"
gnome_session_active || exit 0

command -v gsettings >/dev/null 2>&1 || exit 0
# Tests override GNOME_BUS_SOCKET so this gate stays inside the sandbox;
# production defaults to the real per-user session bus socket.
bus_socket="${GNOME_BUS_SOCKET:-/run/user/$(id -u)/bus}"
[[ -S "$bus_socket" ]] || exit 0
gsettings list-schemas 2>/dev/null | grep -qx org.gnome.desktop.interface || exit 0

# shellcheck source=../../lib/download.sh
source "$(dirname "$0")/../../lib/download.sh"

# Set a gsettings value only when the schema (and its key) exist. Skips are
# logged loudly instead of failing silently: the 2026-06-02 run left dead
# calls in setup_errors.log ("No such schema", values outside valid range).
# "$schema_arg" is "schema" or "schema:/path/" for relocatable schemas.
set_gsetting() {
    local schema_arg="$1"
    local key="$2"
    local value="$3"
    local schema="${schema_arg%%:*}"

    if ! gsettings list-schemas 2>/dev/null | grep -qx "$schema" &&
        ! gsettings list-relocatable-schemas 2>/dev/null | grep -qx "$schema"; then
        echo "SKIP: no such schema '$schema' (key '$key' not set)" >&2
        return 0
    fi
    if ! gsettings list-keys "$schema_arg" 2>/dev/null | grep -qx "$key"; then
        echo "SKIP: schema '$schema' has no key '$key'" >&2
        return 0
    fi
    gsettings set "$schema_arg" "$key" "$value" ||
        echo "WARN: failed to set $schema_arg $key" >&2
}

# Downloaded from garretpatten/wallpapers by config/dotfiles.manifest (pinned commit + sha256).
wallpaper="file://$HOME/.local/share/backgrounds/2026-06-05-20-22-40-trees-and-greenery-forest.png"

set_gsetting org.gnome.desktop.interface color-scheme prefer-dark
set_gsetting org.gnome.desktop.interface enable-animations false
set_gsetting org.gnome.desktop.interface clock-show-date true
set_gsetting org.gnome.desktop.interface clock-show-weekday true
set_gsetting org.gnome.desktop.interface clock-format '24h'
set_gsetting org.gnome.desktop.interface show-battery-percentage false
set_gsetting org.gnome.desktop.interface accent-color 'blue'
set_gsetting org.gnome.desktop.interface gtk-theme 'Yaru-blue-dark'
set_gsetting org.gnome.desktop.interface icon-theme 'Yaru-blue-dark'

set_gsetting org.gnome.desktop.peripherals.touchpad natural-scroll false
set_gsetting org.gnome.desktop.peripherals.touchpad two-finger-scrolling-enabled true
set_gsetting org.gnome.desktop.peripherals.mouse natural-scroll false
set_gsetting org.gnome.desktop.peripherals.keyboard delay 200
set_gsetting org.gnome.desktop.peripherals.keyboard repeat-interval 15

set_gsetting org.gnome.mutter dynamic-workspaces false
set_gsetting org.gnome.mutter edge-tiling false
set_gsetting org.gnome.mutter.keybindings toggle-tiled-left '@as []'
set_gsetting org.gnome.mutter.keybindings toggle-tiled-right '@as []'
set_gsetting org.gnome.desktop.wm.preferences num-workspaces 6
set_gsetting org.gnome.desktop.wm.preferences button-layout ':minimize,maximize,close'
set_gsetting org.gnome.desktop.wm.keybindings switch-to-workspace-1 "['<Control>1']"
set_gsetting org.gnome.desktop.wm.keybindings switch-to-workspace-2 "['<Control>2']"
set_gsetting org.gnome.desktop.wm.keybindings switch-to-workspace-3 "['<Control>3']"
set_gsetting org.gnome.desktop.wm.keybindings switch-to-workspace-4 "['<Control>4']"
set_gsetting org.gnome.desktop.wm.keybindings switch-to-workspace-5 "['<Control>5']"
set_gsetting org.gnome.desktop.wm.keybindings switch-to-workspace-6 "['<Control>6']"

set_gsetting org.gnome.nautilus.preferences show-hidden-files true
# show-image-thumbnails: 26.04 turned the boolean into an enum
# (always/local-only/never) whose default ('local-only') matches the
# reference, so it is intentionally not set here.
set_gsetting org.gnome.nautilus.preferences default-folder-viewer 'icon-view'
set_gsetting org.gnome.nautilus.preferences always-use-location-entry true
set_gsetting org.gnome.nautilus.preferences recursive-search local-only
set_gsetting org.gnome.nautilus.icon-view default-zoom-level 'small-plus'

set_gsetting org.gnome.desktop.background picture-uri "$wallpaper"
set_gsetting org.gnome.desktop.background picture-uri-dark "$wallpaper"
set_gsetting org.gnome.desktop.background picture-options 'zoom'
set_gsetting org.gnome.desktop.screensaver picture-uri "$wallpaper"
set_gsetting org.gnome.desktop.screensaver picture-options 'zoom'

set_gsetting org.gnome.desktop.break-reminders.eyesight play-sound true
set_gsetting org.gnome.desktop.break-reminders.movement duration-seconds 300
set_gsetting org.gnome.desktop.break-reminders.movement interval-seconds 1800
set_gsetting org.gnome.desktop.break-reminders.movement play-sound true
set_gsetting org.gnome.desktop.screen-time-limits daily-limit-seconds 28800

set_gsetting org.gnome.desktop.sound event-sounds false

set_gsetting org.gnome.desktop.search-providers disable-external false

set_gsetting org.gnome.settings-daemon.plugins.color night-light-enabled true
set_gsetting org.gnome.settings-daemon.plugins.color night-light-schedule-automatic false
set_gsetting org.gnome.settings-daemon.plugins.color night-light-schedule-from 20.0
set_gsetting org.gnome.settings-daemon.plugins.color night-light-schedule-to 6.0
set_gsetting org.gnome.settings-daemon.plugins.color night-light-temperature 2700

set_gsetting org.gnome.desktop.screensaver lock-enabled true
set_gsetting org.gnome.desktop.session idle-delay 0
set_gsetting org.gnome.desktop.screensaver idle-activation-enabled true
set_gsetting org.gnome.desktop.screensaver lock-delay 0

set_gsetting org.gnome.desktop.privacy remember-recent-files false
set_gsetting org.gnome.desktop.privacy remove-old-temp-files true
set_gsetting org.gnome.desktop.privacy report-technical-problems false

set_gsetting org.gnome.settings-daemon.plugins.power idle-dim false
set_gsetting org.gnome.settings-daemon.plugins.power power-button-action 'suspend'
set_gsetting org.gnome.settings-daemon.plugins.power sleep-inactive-ac-timeout 3600
set_gsetting org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type 'nothing'
set_gsetting org.gnome.settings-daemon.plugins.power sleep-inactive-battery-type 'nothing'

set_gsetting org.gnome.system.location enabled false

# Ghostty quick-terminal global shortcut (relocatable per-application schema;
# dconf path mirrors the reference machine).
set_gsetting org.gnome.settings-daemon.global-shortcuts applications "['com.mitchellh.ghostty']"
set_gsetting \
    'org.gnome.settings-daemon.global-shortcuts.application:/org/gnome/settings-daemon/plugins/global-shortcuts/com.mitchellh.ghostty/' \
    shortcuts "[('SHIFT+LOGO+space', {'shortcuts': <['<Shift><Super>space']>, 'description': <'toggle_quick_terminal'>})]"

# Shell extensions: every uuid except blur-my-shell comes from the
# gnome-shell-extension-* apt packages; blur-my-shell is not in apt, so its
# release bundle is installed user-scope (matching the reference machine).
# A freshly installed extension needs a shell restart before "enable"
# succeeds; skips and failures are logged loudly.
if command -v gnome-extensions >/dev/null 2>&1; then
    if ! gnome-extensions list 2>/dev/null | grep -qx 'blur-my-shell@aunetx'; then
        if blur_my_shell_tag=$(github_latest_release_tag aunetx/blur-my-shell); then
            blur_my_shell_zip="$TEMP_DIR/blur-my-shell@aunetx.shell-extension.zip"
            # %40 is the URL-encoded @ in the published asset name.
            if download_file \
                "https://github.com/aunetx/blur-my-shell/releases/download/${blur_my_shell_tag}/blur-my-shell%40aunetx.shell-extension.zip" \
                "$blur_my_shell_zip"; then
                gnome-extensions install "$blur_my_shell_zip" ||
                    echo 'WARN: gnome-extensions install blur-my-shell failed' >&2
            else
                echo 'WARNING: blur-my-shell release bundle download failed' >&2
            fi
        fi
    fi

    for extension in \
        user-theme@gnome-shell-extensions.gcampax.github.com \
        drive-menu@gnome-shell-extensions.gcampax.github.com \
        ding@rastersoft.com \
        tiling-assistant@ubuntu.com \
        blur-my-shell@aunetx \
        ubuntu-appindicators@ubuntu.com; do
        if gnome-extensions list 2>/dev/null | grep -qx "$extension"; then
            gnome-extensions enable "$extension" ||
                echo "WARN: could not enable $extension (shell restart needed?)" >&2
        else
            echo "SKIP: extension not installed: $extension" >&2
        fi
    done

    gnome-extensions disable ubuntu-dock@ubuntu.com ||
        echo 'WARN: could not disable ubuntu-dock@ubuntu.com' >&2
fi
