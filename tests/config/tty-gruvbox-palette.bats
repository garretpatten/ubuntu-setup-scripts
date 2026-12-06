#!/usr/bin/env bats
# Unit tests for src/scripts/config/system/tty-gruvbox-palette.sh: the
# setvtrgb/kbd guard, palette and unit installation into the sandboxed
# system paths, immediate palette application, unit enablement, and the
# non-Linux skip — against the sudo/systemctl/setvtrgb stubs.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../helpers/setup
    common_setup
    PALETTE_SCRIPT="$REAL_SCRIPTS_DIR/config/system/tty-gruvbox-palette.sh"
    FAKE_ROOT="$SANDBOX/fake-root"
    export VTRGB_PALETTE_FILE="$FAKE_ROOT/etc/vtrgb-gruvbox"
    export VTRGB_UNIT_FILE="$FAKE_ROOT/etc/systemd/system/console-gruvbox.service"
    export SUDO_SANDBOX_ROOT="$FAKE_ROOT"
    mkdir -p "$FAKE_ROOT"
}

teardown() {
    common_teardown
}

expected_palette_rows() {
    printf '%s\n' \
        '29,204,152,215,69,177,104,168,146,251,184,250,131,211,142,235' \
        '32,36,151,153,133,98,157,153,131,73,187,189,165,134,192,219' \
        '33,29,26,33,136,134,106,132,116,52,38,47,152,155,124,178'
}

@test "tty-gruvbox-palette skips cleanly on non-Linux" {
    run env OSTYPE=darwin bash "$PALETTE_SCRIPT"
    assert_success
    refute_stub_call '^sudo '
    refute_stub_call '^setvtrgb '
}

@test "tty-gruvbox-palette skips loudly without setvtrgb" {
    # A PATH without the setvtrgb stub emulates a machine missing kbd.
    local toolbox="$SANDBOX/toolbox"
    mkdir -p "$toolbox"
    local tool
    for tool in bash sudo systemctl; do
        ln -s "$(command -v "$tool")" "$toolbox/$tool"
    done
    run env PATH="$toolbox" TEMP_DIR="$TEMP_DIR" \
        VTRGB_PALETTE_FILE="$VTRGB_PALETTE_FILE" \
        VTRGB_UNIT_FILE="$VTRGB_UNIT_FILE" \
        bash "$PALETTE_SCRIPT"
    assert_success
    assert_output --partial 'SKIP: setvtrgb not installed'
    refute_stub_call '^sudo '
}

@test "tty-gruvbox-palette installs palette and unit, applies and enables" {
    run bash "$PALETTE_SCRIPT"
    assert_success

    # The palette file holds the gruvbox rows in kbd's R/G/B row format.
    assert_file_exists "$VTRGB_PALETTE_FILE"
    run cmp <(expected_palette_rows) "$VTRGB_PALETTE_FILE"
    assert_success

    # The unit re-applies the palette after systemd-vconsole-setup at boot.
    assert_file_exists "$VTRGB_UNIT_FILE"
    run grep -E "^ExecStart=.*setvtrgb $VTRGB_PALETTE_FILE\$" "$VTRGB_UNIT_FILE"
    assert_success
    run grep -F 'After=systemd-vconsole-setup.service' "$VTRGB_UNIT_FILE"
    assert_success
    run grep -F 'WantedBy=multi-user.target' "$VTRGB_UNIT_FILE"
    assert_success

    # Immediate apply plus boot-time enablement.
    assert_stub_call "^sudo .*/setvtrgb $VTRGB_PALETTE_FILE\$"
    assert_stub_call "^systemctl enable console-gruvbox.service\$"
    assert_stub_call '^systemctl daemon-reload$'
}

@test "tty-gruvbox-palette re-run reinstalls both files and re-enables" {
    run bash "$PALETTE_SCRIPT"
    assert_success
    local install_calls
    install_calls="$(grep -c '^sudo install -m 644 ' "$STUB_CALL_LOG")"
    if [[ "$install_calls" != 2 ]]; then
        fail "expected exactly two file installs on the first run"
    fi

    # The script rewrites both files and runs enable unconditionally on
    # every run; re-running must converge, not skip.
    run bash "$PALETTE_SCRIPT"
    assert_success
    install_calls="$(grep -c '^sudo install -m 644 ' "$STUB_CALL_LOG")"
    if [[ "$install_calls" != 4 ]]; then
        fail "re-run should reinstall both files (got $install_calls)"
    fi
}

@test "tty-gruvbox-palette enables the unit on every run" {
    # enable is unconditional in the script; whether the unit stayed enabled
    # is validated afterwards by validate_config_tty_palette.
    run bash "$PALETTE_SCRIPT"
    assert_success
    assert_stub_call '^systemctl enable console-gruvbox.service$'
}

@test "tty-gruvbox-palette warns when the unit cannot be enabled" {
    export SYSTEMCTL_FAIL=1
    run bash "$PALETTE_SCRIPT"
    assert_success
    assert_output --partial 'WARN: could not enable the palette unit'
}

@test "tty-gruvbox-palette fails loudly when the palette install fails" {
    # Without SUDO_SANDBOX_ROOT the sudo stub refuses real system paths,
    # so point the palette at the real /etc location to force the failure.
    unset SUDO_SANDBOX_ROOT
    export VTRGB_PALETTE_FILE="/etc/vtrgb-gruvbox"
    run bash "$PALETTE_SCRIPT"
    assert_failure
    assert_output --partial 'WARNING: could not install the gruvbox palette'
}
