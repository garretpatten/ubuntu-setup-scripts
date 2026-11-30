#!/usr/bin/env bats
# Unit tests for src/scripts/config/system/gdm-wallpaper.sh: wallpaper
# resolution (override vs picture-uri), theme extraction, the
# #lockDialogGroup repaint, manifest generation, alternatives
# registration, and the wallpaper/theme hash idempotence guard — against
# the sandboxed gsettings/gresource/glib-compile-resources/
# update-alternatives stubs.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../helpers/setup
    common_setup
    GDM_SCRIPT="$REAL_SCRIPTS_DIR/config/system/gdm-wallpaper.sh"
    FAKE_ROOT="$SANDBOX/fake-root"
    THEME_GRESOURCE="$FAKE_ROOT/usr/share/gnome-shell/gdm-theme.gresource"
    RESOURCE_ROOT="$SANDBOX/theme-resources"
    export GDM_THEME_GRESOURCE="$THEME_GRESOURCE"
    export GDM_WALLPAPER_SNAPSHOT="$FAKE_ROOT/usr/local/share/backgrounds/garret-wallpaper.png"
    export GDM_CUSTOM_THEME_DIR="$FAKE_ROOT/usr/local/share/gnome-shell/theme/Custom"
    export GRESOURCE_STUB_ROOT="$RESOURCE_ROOT"

    mkdir -p "$FAKE_ROOT/usr/share/gnome-shell" "$RESOURCE_ROOT/Yaru" "$RESOURCE_ROOT/assets"
    printf 'fake theme payload\n' >"$THEME_GRESOURCE"
    # Yaru-shaped CSS: a one-line rule in gdm.css, multi-line rules in the
    # Yaru CSS (closing brace on the background-color line), one CSS
    # without the rule, and non-CSS resources.
    printf '#lockDialogGroup { background-color: #222222; }\n' >"$RESOURCE_ROOT/gdm.css"
    printf '#lockDialogGroup {\n  background-color: #222222; }\n' >"$RESOURCE_ROOT/Yaru/gnome-shell.css"
    printf '#lockDialogGroup {\n  background-color: black; }\n' >"$RESOURCE_ROOT/Yaru/gnome-shell-high-contrast.css"
    printf 'body { font-size: 10pt; }\n' >"$RESOURCE_ROOT/Yaru/gnome-shell-dark.css"
    printf '<svg></svg>\n' >"$RESOURCE_ROOT/assets/noise.svg"
    printf 'fake wallpaper bytes\n' >"$SANDBOX/wallpaper.png"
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
# nothing), so the session-gated path must skip cleanly.
run_without_session() {
    unset XDG_CURRENT_DESKTOP DESKTOP_SESSION GNOME_SHELL_SESSION_MODE
    mkdir -p "$SANDBOX/nosession-bin"
    printf '#!/bin/bash\nexit 1\n' >"$SANDBOX/nosession-bin/loginctl"
    chmod +x "$SANDBOX/nosession-bin/loginctl"
    run env PATH="$SANDBOX/nosession-bin:$PATH" bash "$GDM_SCRIPT"
}

@test "gdm-wallpaper skips cleanly when the greeter theme gresource is missing" {
    export GDM_THEME_GRESOURCE="$SANDBOX/no-such-gresource"
    run bash "$GDM_SCRIPT"
    assert_success
    refute_stub_call '^gresource '
    refute_stub_call '^glib-compile-resources '
    refute_stub_call '^sudo '
}

@test "gdm-wallpaper skips cleanly with no GNOME session and no source override" {
    run_without_session
    assert_success
    refute_stub_call '^glib-compile-resources '
    refute_stub_call '^sudo '
}

@test "gdm-wallpaper skips cleanly when picture-uri is unset in a session" {
    fake_gnome_session
    run bash "$GDM_SCRIPT"
    assert_success
    assert_stub_call '^gsettings get org\.gnome\.desktop\.background picture-uri$'
    refute_stub_call '^glib-compile-resources '
    refute_stub_call '^sudo '
}

@test "gdm-wallpaper prefers GDM_WALLPAPER_SOURCE over picture-uri" {
    printf 'other wallpaper\n' >"$SANDBOX/other-wallpaper.png"
    export GDM_WALLPAPER_SOURCE="$SANDBOX/wallpaper.png"
    export GSETTINGS_STUB_VALUES="org.gnome.desktop.background|picture-uri|'file://$SANDBOX/other-wallpaper.png'"
    run bash "$GDM_SCRIPT"
    assert_success
    refute_stub_call '^gsettings '
    run cmp "$SANDBOX/wallpaper.png" "$GDM_WALLPAPER_SNAPSHOT"
    assert_success
}

@test "gdm-wallpaper builds and registers the custom greeter theme from picture-uri" {
    fake_gnome_session
    export GSETTINGS_STUB_VALUES="org.gnome.desktop.background|picture-uri|'file://$SANDBOX/wallpaper.png'"
    run bash "$GDM_SCRIPT"
    assert_success

    # Wallpaper snapshot to the world-readable system path.
    assert_file_exists "$GDM_WALLPAPER_SNAPSHOT"
    run cmp "$SANDBOX/wallpaper.png" "$GDM_WALLPAPER_SNAPSHOT"
    assert_success
    assert_stub_call '^sudo install -d -m 755 .*backgrounds$'
    assert_stub_call '^sudo install -m 644 .*wallpaper\.png .*garret-wallpaper\.png$'

    # Every theme resource was extracted and the manifest lists them all.
    local build_dir
    build_dir="$(find "$TEMP_DIR" -maxdepth 1 -type d -name 'gdm-theme.*' | head -n1)"
    assert_file_exists "$build_dir/sourcedir/gdm.css"
    assert_file_exists "$build_dir/sourcedir/Yaru/gnome-shell.css"
    assert_file_exists "$build_dir/sourcedir/assets/noise.svg"
    assert_file_exists "$build_dir/sourcedir/wallpaper.png"
    run grep -c '<file>' "$build_dir/gnome-shell-theme.gresource.xml"
    assert_output 6
    run grep -F '<file>wallpaper.png</file>' "$build_dir/gnome-shell-theme.gresource.xml"
    assert_success
    assert_stub_call '^gresource extract .*/gdm-theme\.gresource /org/gnome/shell/theme/gdm\.css$'
    assert_stub_call '^gresource extract .*/gdm-theme\.gresource /org/gnome/shell/theme/assets/noise\.svg$'

    # The repaint matches the machine's patched rule in both CSS shapes.
    local expected
    expected=$'#lockDialogGroup {\n  background: url(resource:///org/gnome/shell/theme/wallpaper.png);\n  background-size: cover;\n  background-repeat: no-repeat;\n  background-color: #222222; }'
    run cat "$build_dir/sourcedir/gdm.css"
    assert_output "$expected"
    run cat "$build_dir/sourcedir/Yaru/gnome-shell-high-contrast.css"
    assert_output "$expected"
    # CSS without the rule is untouched.
    run cat "$build_dir/sourcedir/Yaru/gnome-shell-dark.css"
    assert_output 'body { font-size: 10pt; }'

    # Compile, install, and alternatives registration.
    assert_stub_call '^glib-compile-resources --sourcedir=.* --target=.*gnome-shell-theme\.gresource .*gnome-shell-theme\.gresource\.xml$'
    assert_file_exists "$GDM_CUSTOM_THEME_DIR/gnome-shell-theme.gresource"
    assert_stub_call '^sudo install -m 644 .*gnome-shell-theme\.gresource .*gnome-shell-theme\.gresource$'
    assert_stub_call '^sudo update-alternatives --install .*gdm-theme\.gresource gdm-theme\.gresource .*gnome-shell-theme\.gresource 20$'
    assert_stub_call '^sudo update-alternatives --auto gdm-theme\.gresource$'

    # The state file records both hashes for the idempotence guard.
    local wallpaper_hash theme_hash
    wallpaper_hash="$(sha256sum "$SANDBOX/wallpaper.png" | awk '{print $1}')"
    theme_hash="$(sha256sum "$THEME_GRESOURCE" | awk '{print $1}')"
    run cat "$GDM_CUSTOM_THEME_DIR/gdm-wallpaper-state"
    assert_output "wallpaper $wallpaper_hash
theme $theme_hash"
}

@test "gdm-wallpaper re-run skips the build when wallpaper and theme are unchanged" {
    export GDM_WALLPAPER_SOURCE="$SANDBOX/wallpaper.png"
    run bash "$GDM_SCRIPT"
    assert_success
    run bash "$GDM_SCRIPT"
    assert_success
    assert_output --partial 'SKIP: gdm theme already built from this wallpaper'
    if [[ "$(grep -c '^glib-compile-resources ' "$STUB_CALL_LOG")" != 1 ]]; then
        fail "re-run should not rebuild the gresource"
    fi
    if [[ "$(grep -c '^gresource extract ' "$STUB_CALL_LOG")" != 5 ]]; then
        fail "re-run should not re-extract theme resources"
    fi
}

@test "gdm-wallpaper rebuilds when the active theme gresource changes" {
    export GDM_WALLPAPER_SOURCE="$SANDBOX/wallpaper.png"
    run bash "$GDM_SCRIPT"
    assert_success
    printf 'upgraded theme payload\n' >>"$THEME_GRESOURCE"
    run bash "$GDM_SCRIPT"
    assert_success
    if [[ "$(grep -c '^glib-compile-resources ' "$STUB_CALL_LOG")" != 2 ]]; then
        fail "expected a rebuild after the theme gresource changed"
    fi
}

@test "gdm-wallpaper rebuilds and re-snapshots when the wallpaper changes" {
    export GDM_WALLPAPER_SOURCE="$SANDBOX/wallpaper.png"
    run bash "$GDM_SCRIPT"
    assert_success
    printf 'new wallpaper bytes\n' >"$SANDBOX/wallpaper.png"
    run bash "$GDM_SCRIPT"
    assert_success
    if [[ "$(grep -c '^glib-compile-resources ' "$STUB_CALL_LOG")" != 2 ]]; then
        fail "expected a rebuild after the wallpaper changed"
    fi
    run cmp "$SANDBOX/wallpaper.png" "$GDM_WALLPAPER_SNAPSHOT"
    assert_success
}

@test "gdm-wallpaper skips loudly without glib-compile-resources" {
    export GDM_WALLPAPER_SOURCE="$SANDBOX/wallpaper.png"
    local toolbox="$SANDBOX/toolbox"
    mkdir -p "$toolbox"
    local tool
    for tool in bash readlink; do
        ln -s "$(command -v "$tool")" "$toolbox/$tool"
    done
    run env PATH="$toolbox" bash "$GDM_SCRIPT"
    assert_success
    assert_output --partial 'SKIP: glib-compile-resources not installed'
}
