#!/usr/bin/env bats
# Unit tests for src/scripts/config/system/gnome-gsettings.sh, exercised
# against the stubbed gsettings/gnome-extensions session (no real GNOME
# session, host bus socket, or dconf is touched).
# shellcheck disable=SC2032,SC2329

setup() {
    load ../helpers/setup
    common_setup
    GNOME_GSETTINGS_SCRIPT="$REAL_SCRIPTS_DIR/config/system/gnome-gsettings.sh"
}

teardown() {
    common_teardown
}

# Run the script in a deterministic fake GNOME session: desktop env signals,
# a sandbox session-bus socket, and the stub backends on PATH.
run_in_fake_session() {
    if ! command -v python3 >/dev/null 2>&1; then
        skip 'python3 required to fake the session bus socket'
    fi
    mkdir -p "$SANDBOX/run"
    local bus_socket="$SANDBOX/run/bus"
    python3 -c "import socket; socket.socket(socket.AF_UNIX).bind('$bus_socket')"
    export XDG_CURRENT_DESKTOP='ubuntu:GNOME'
    unset DESKTOP_SESSION GNOME_SHELL_SESSION_MODE
    export GNOME_BUS_SOCKET="$bus_socket"
    run bash "$GNOME_GSETTINGS_SCRIPT"
}

@test "gnome-gsettings issues the setting commands in a schema-present session" {
    run_in_fake_session
    assert_success
    assert_stub_call '^gsettings set org\.gnome\.desktop\.interface color-scheme prefer-dark$'
    assert_stub_call '^gsettings set org\.gnome\.mutter dynamic-workspaces false$'
    assert_stub_call '^gsettings set org\.gnome\.desktop\.wm\.keybindings switch-to-workspace-6'
    assert_stub_call "^gsettings set org\.gnome\.desktop\.background picture-uri file://$HOME/"
    assert_stub_call '^gsettings set org\.gnome\.system\.location enabled false$'
    # The relocatable Ghostty shortcut schema is set too.
    assert_stub_call '^gsettings set org\.gnome\.settings-daemon\.global-shortcuts\.application:'
    # The whole settings list ran, not just the first schema. A floor (not
    # an exact count) so newly added settings do not break the test.
    local set_count
    set_count="$(grep -c '^gsettings set ' "$STUB_CALL_LOG")"
    if (( set_count < 55 )); then
        fail "only $set_count 'gsettings set' calls issued (expected at least 55)"
    fi
    # No schema/key skips or gsettings warnings in a fully present session.
    # (The gnome-extensions block logs its own SKIP lines for uninstalled
    # extensions, which is expected here.)
    refute_output --partial 'SKIP: no such schema'
    refute_output --partial 'has no key'
    refute_output --partial 'WARN:'
}

@test "gnome-gsettings skips cleanly when no schemas exist" {
    export GSETTINGS_STUB_MODE=absent
    run_in_fake_session
    assert_success
    assert_stub_call '^gsettings list-schemas$'
    refute_stub_call '^gsettings set '
    refute_output --partial 'WARN:'
}

@test "gnome-gsettings skips a missing key without failing the run" {
    export GSETTINGS_STUB_MISSING_KEYS='num-workspaces'
    run_in_fake_session
    assert_success
    assert_output --partial "SKIP: schema 'org.gnome.desktop.wm.preferences' has no key 'num-workspaces'"
    refute_stub_call '^gsettings set org\.gnome\.desktop\.wm\.preferences num-workspaces'
    # Every other setting still applied.
    assert_stub_call '^gsettings set org\.gnome\.desktop\.interface color-scheme prefer-dark$'
}

@test "gnome-gsettings skips a missing schema without failing the run" {
    export GSETTINGS_STUB_MISSING_SCHEMAS='org.gnome.system.location'
    run_in_fake_session
    assert_success
    assert_output --partial "SKIP: no such schema 'org.gnome.system.location'"
    refute_stub_call '^gsettings set org\.gnome\.system\.location'
    assert_stub_call '^gsettings set org\.gnome\.desktop\.interface color-scheme prefer-dark$'
}
