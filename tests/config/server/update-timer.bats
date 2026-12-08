#!/usr/bin/env bats
# Unit tests for src/scripts/config/server/update-timer.sh: unit writes,
# SERVER_UPDATE_TIME sourcing/validation, idempotent re-runs, and the
# best-effort upgrade steps feeding the guarded reboot window (issue #123).
# shellcheck disable=SC2030,SC2031

setup() {
    load ../../helpers/setup
    common_setup
    UPDATE_SCRIPT="$REAL_SCRIPTS_DIR/config/server/update-timer.sh"
    FAKE_ROOT="$SANDBOX/fake-root"
    export SUDO_SANDBOX_ROOT="$FAKE_ROOT"
    SERVICE="$FAKE_ROOT/etc/systemd/system/server-update.service"
    TIMER="$FAKE_ROOT/etc/systemd/system/server-update.timer"
    EXTRAS="$HOME/.server-extras"
    mkdir -p "$FAKE_ROOT/etc/systemd/system"
}

teardown() {
    common_teardown
}

@test "update-timer writes best-effort upgrade steps and the nightly catch-up timer" {
    run bash "$UPDATE_SCRIPT"
    assert_success
    assert_file_exists "$SERVICE"
    assert_file_exists "$TIMER"
    run grep -F 'ExecStart=-/usr/bin/apt-get -o DPkg::Lock::Timeout=600 update' "$SERVICE"
    assert_success
    run grep -F 'DEBIAN_FRONTEND=noninteractive /usr/bin/apt-get' "$SERVICE"
    assert_success
    run grep -F -- '--force-confdef' "$SERVICE"
    assert_success
    run grep -F -- '--force-confold' "$SERVICE"
    assert_success
    run grep -F ' upgrade -y' "$SERVICE"
    assert_success
    run grep -F 'OnCalendar=*-*-* 00:30:00' "$TIMER"
    assert_success
    run grep -F 'Persistent=true' "$TIMER"
    assert_success
    assert_stub_call '^sudo systemctl daemon-reload$'
    assert_stub_call '^sudo systemctl enable --now server-update\.timer$'
}

@test "update-timer bakes SERVER_UPDATE_TIME from the extras file" {
    printf 'SERVER_UPDATE_TIME="01:15"\n' >"$EXTRAS"
    run bash "$UPDATE_SCRIPT"
    assert_success
    run grep -F 'OnCalendar=*-*-* 01:15:00' "$TIMER"
    assert_success
}

@test "update-timer falls back to 00:30 on an invalid SERVER_UPDATE_TIME" {
    export SERVER_UPDATE_TIME="25:99"
    run bash "$UPDATE_SCRIPT"
    assert_success
    assert_output --partial 'WARN: invalid SERVER_UPDATE_TIME'
    run grep -F 'OnCalendar=*-*-* 00:30:00' "$TIMER"
    assert_success
}

@test "update-timer re-run never rewrites existing units" {
    run bash "$UPDATE_SCRIPT"
    assert_success
    run bash "$UPDATE_SCRIPT"
    assert_success
    if [[ "$(grep -c '^sudo tee /etc/systemd/system/server-update' "$STUB_CALL_LOG")" != 2 ]]; then
        fail "unit files were rewritten on the second run"
    fi
}
