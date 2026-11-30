#!/usr/bin/env bats
# Unit tests for src/scripts/config/system/gnome-login-apps.sh: extension
# enablement (gsettings append + the gnome-extensions attempt), workspace
# pinning, autostart generation with field codes stripped, and the stale
# entry cleanup — against the stubbed gsettings/gnome-extensions session.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../helpers/setup
    common_setup
    LOGIN_APPS_SCRIPT="$REAL_SCRIPTS_DIR/config/system/gnome-login-apps.sh"
    SYSTEM_APPS="$SANDBOX/system-applications"
    SNAP_APPS="$SANDBOX/snap-applications"
    USER_APPS="$HOME/.local/share/applications"
    export DESKTOP_APPS_SYSTEM_DIR="$SYSTEM_APPS"
    export DESKTOP_APPS_SNAP_DIR="$SNAP_APPS"
    mkdir -p "$SYSTEM_APPS" "$SNAP_APPS" "$USER_APPS"
}

teardown() {
    common_teardown
}

# Deterministic fake GNOME session: desktop env signals plus a sandbox
# session-bus socket, so the real host session never matters.
fake_gnome_session() {
    if ! command -v python3 >/dev/null 2>&1; then
        skip 'python3 required to fake the session bus socket'
    fi
    mkdir -p "$SANDBOX/run"
    local bus_socket="$SANDBOX/run/bus"
    python3 -c "import socket; socket.socket(socket.AF_UNIX).bind('$bus_socket')"
    export XDG_CURRENT_DESKTOP='ubuntu:GNOME'
    unset DESKTOP_SESSION GNOME_SHELL_SESSION_MODE
    export GNOME_BUS_SOCKET="$bus_socket"
}

# Run with every GNOME session signal hidden (a loginctl that lists
# nothing), so the script must exit without side effects.
run_without_session() {
    unset XDG_CURRENT_DESKTOP DESKTOP_SESSION GNOME_SHELL_SESSION_MODE
    mkdir -p "$SANDBOX/nosession-bin"
    printf '#!/bin/bash\nexit 1\n' >"$SANDBOX/nosession-bin/loginctl"
    chmod +x "$SANDBOX/nosession-bin/loginctl"
    run env PATH="$SANDBOX/nosession-bin:$PATH" bash "$LOGIN_APPS_SCRIPT"
}

# Minimal desktop file whose Exec line carries $2 verbatim.
write_desktop_file() {
    local path="$1" exec_line="$2"
    {
        printf '[Desktop Entry]\n'
        printf 'Type=Application\n'
        printf 'Name=App\n'
        printf 'Exec=%s\n' "$exec_line"
    } >"$path"
}

# brave-browser.desktop with a per-action Exec line carrying codes too.
write_brave_source() {
    write_desktop_file "$SYSTEM_APPS/brave-browser.desktop" '/usr/bin/brave-browser-stable %U'
    {
        printf '\n[Desktop Action new-window]\n'
        printf 'Name=New Window\n'
        printf 'Exec=/usr/bin/brave-browser-stable --new-window %%U\n'
    } >>"$SYSTEM_APPS/brave-browser.desktop"
}

@test "gnome-login-apps appends auto-move-windows to an empty enabled-extensions" {
    fake_gnome_session
    export GSETTINGS_STUB_VALUES="org.gnome.shell|enabled-extensions|@as []"
    run bash "$LOGIN_APPS_SCRIPT"
    assert_success
    assert_stub_call "^gsettings set org\\.gnome\\.shell enabled-extensions \\['auto-move-windows@gnome-shell-extensions\\.gcampax\\.github\\.com'\\]$"
}

@test "gnome-login-apps appends to a non-empty enabled-extensions list" {
    fake_gnome_session
    export GSETTINGS_STUB_VALUES="org.gnome.shell|enabled-extensions|['ding@rastersoft.com']"
    run bash "$LOGIN_APPS_SCRIPT"
    assert_success
    assert_stub_call "^gsettings set org\\.gnome\\.shell enabled-extensions \\['ding@rastersoft\\.com', 'auto-move-windows@gnome-shell-extensions\\.gcampax\\.github\\.com'\\]$"
}

@test "gnome-login-apps does not duplicate an already-enabled extension" {
    fake_gnome_session
    export GSETTINGS_STUB_VALUES="org.gnome.shell|enabled-extensions|['ding@rastersoft.com', 'auto-move-windows@gnome-shell-extensions.gcampax.github.com']"
    run bash "$LOGIN_APPS_SCRIPT"
    assert_success
    refute_stub_call '^gsettings set org\.gnome\.shell enabled-extensions'
}

@test "gnome-login-apps pins the machine application list and attempts the live enable" {
    fake_gnome_session
    run bash "$LOGIN_APPS_SCRIPT"
    assert_success
    assert_stub_call "^gsettings set org\\.gnome\\.shell\\.extensions\\.auto-move-windows application-list \\['com\\.mitchellh\\.ghostty\\.desktop:1', 'brave-browser\\.desktop:2', 'com\\.brave\\.Browser\\.desktop:2', 'brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default\\.desktop:3', 'grok-bot\\.desktop:3', 'obsidian_obsidian\\.desktop:4', 'signal-desktop\\.desktop:5'\\]$"
    # The stub lists no extensions, so the live enable takes its SKIP path.
    assert_stub_call '^gnome-extensions list$'
    assert_output --partial 'SKIP: extension not installed: auto-move-windows@gnome-shell-extensions.gcampax.github.com'
}

@test "gnome-login-apps generates six autostart entries with field codes stripped" {
    fake_gnome_session
    write_desktop_file "$USER_APPS/com.mitchellh.ghostty.desktop" '/usr/bin/ghostty %F'
    write_brave_source
    write_desktop_file "$USER_APPS/brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default.desktop" \
        '/opt/brave.com/brave/brave-browser --profile-directory=Default --app-id=ggjocahimgaohmigbfhghnlfcnjemagj -- %U'
    # A decoy in the system dir proves the user dir wins the search order.
    write_desktop_file "$SYSTEM_APPS/brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default.desktop" '/usr/bin/decoy-brave %U'
    write_desktop_file "$SYSTEM_APPS/grok-bot.desktop" '/usr/bin/grok-bot %u'
    write_desktop_file "$SNAP_APPS/obsidian_obsidian.desktop" '/snap/bin/obsidian %U'
    write_desktop_file "$SYSTEM_APPS/signal-desktop.desktop" '/usr/bin/signal-desktop --start-in-tray %U'

    run bash "$LOGIN_APPS_SCRIPT"
    assert_success

    local autostart="$HOME/.config/autostart" app
    for app in \
        com.mitchellh.ghostty.desktop \
        brave-browser.desktop \
        brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default.desktop \
        grok-bot.desktop \
        obsidian_obsidian.desktop \
        signal-desktop.desktop; do
        assert_file_exists "$autostart/$app"
        if grep -q '^Exec=.*%[UuFf]' "$autostart/$app"; then
            fail "field codes remain in $app"
        fi
        grep -q '^X-GNOME-Autostart-enabled=true$' "$autostart/$app" ||
            fail "missing X-GNOME-Autostart-enabled in $app"
    done

    # Exactly six entries; the com.brave.Browser.desktop alias is deduped.
    assert_file_not_exists "$autostart/com.brave.Browser.desktop"
    local count
    count="$(find "$autostart" -name '*.desktop' | wc -l)"
    if [[ "$count" != 6 ]]; then
        fail "expected 6 autostart entries, got $count"
    fi

    local expected_brave
    expected_brave=$'Exec=/usr/bin/brave-browser-stable\nExec=/usr/bin/brave-browser-stable --new-window'
    run grep '^Exec=' "$autostart/brave-browser.desktop"
    assert_output "$expected_brave"
    # The lone '--' separator went away together with the codes, and the
    # user-dir source won over the system-dir decoy.
    run grep '^Exec=' "$autostart/brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default.desktop"
    assert_output 'Exec=/opt/brave.com/brave/brave-browser --profile-directory=Default --app-id=ggjocahimgaohmigbfhghnlfcnjemagj'
    run grep '^Exec=' "$autostart/obsidian_obsidian.desktop"
    assert_output 'Exec=/snap/bin/obsidian'
    run grep '^Exec=' "$autostart/signal-desktop.desktop"
    assert_output 'Exec=/usr/bin/signal-desktop --start-in-tray'
    run grep '^Exec=' "$autostart/com.mitchellh.ghostty.desktop"
    assert_output 'Exec=/usr/bin/ghostty'
    run grep '^Exec=' "$autostart/grok-bot.desktop"
    assert_output 'Exec=/usr/bin/grok-bot'
}

@test "gnome-login-apps removes stale entries that resolve to a pinned app" {
    fake_gnome_session
    write_brave_source
    local autostart="$HOME/.config/autostart"
    mkdir -p "$autostart"
    # A stale alias from an older run plus an unrelated user entry.
    write_desktop_file "$autostart/com.brave.Browser.desktop" '/usr/bin/brave-browser-stable %U'
    write_desktop_file "$autostart/keep-me.desktop" '/usr/bin/keep-me'
    run bash "$LOGIN_APPS_SCRIPT"
    assert_success
    assert_file_not_exists "$autostart/com.brave.Browser.desktop"
    assert_file_exists "$autostart/keep-me.desktop"
    assert_file_exists "$autostart/brave-browser.desktop"
}

@test "gnome-login-apps skips missing desktop files without failing the run" {
    fake_gnome_session
    write_desktop_file "$SYSTEM_APPS/signal-desktop.desktop" '/usr/bin/signal-desktop %U'
    run bash "$LOGIN_APPS_SCRIPT"
    assert_success
    assert_output --partial 'SKIP: no desktop file found for com.mitchellh.ghostty.desktop'
    assert_file_exists "$HOME/.config/autostart/signal-desktop.desktop"
}

@test "gnome-login-apps skips workspace pinning when the extension schema is absent" {
    fake_gnome_session
    export GSETTINGS_STUB_MISSING_SCHEMAS='org.gnome.shell.extensions.auto-move-windows'
    run bash "$LOGIN_APPS_SCRIPT"
    assert_success
    assert_output --partial 'SKIP: auto-move-windows schema not installed'
    refute_stub_call '^gsettings set org\.gnome\.shell\.extensions\.auto-move-windows'
    assert_stub_call '^gsettings set org\.gnome\.shell enabled-extensions'
}

@test "gnome-login-apps exits cleanly when the org.gnome.shell schema is absent" {
    fake_gnome_session
    export GSETTINGS_STUB_MISSING_SCHEMAS='org.gnome.shell'
    run bash "$LOGIN_APPS_SCRIPT"
    assert_success
    refute_stub_call '^gsettings set '
    assert_file_not_exists "$HOME/.config/autostart"
}

@test "gnome-login-apps exits without side effects when no GNOME session is active" {
    run_without_session
    assert_success
    refute_stub_call '^gsettings '
    assert_file_not_exists "$HOME/.config/autostart"
}
