#!/usr/bin/env bats
# Unit tests for src/scripts/config/server/maintenance-timer.sh.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../../helpers/setup
    common_setup
    MAINT_SCRIPT="$REAL_SCRIPTS_DIR/config/server/maintenance-timer.sh"
    FAKE_ROOT="$SANDBOX/fake-root"
    export SUDO_SANDBOX_ROOT="$FAKE_ROOT"
    SERVICE="$FAKE_ROOT/etc/systemd/system/server-maintenance.service"
    TIMER="$FAKE_ROOT/etc/systemd/system/server-maintenance.timer"
    mkdir -p "$FAKE_ROOT/etc/systemd/system"
}

teardown() {
    common_teardown
}

@test "maintenance-timer writes best-effort steps and the weekly catch-up timer" {
    run bash "$MAINT_SCRIPT"
    assert_success
    assert_file_exists "$SERVICE"
    assert_file_exists "$TIMER"
    run grep -F 'ExecStart=-/usr/bin/apt-get autoremove --purge -y' "$SERVICE"
    assert_success
    run grep -F 'ExecStart=-/usr/bin/apt-get autoclean' "$SERVICE"
    assert_success
    run grep -F 'ExecStart=-/usr/bin/docker system prune -f' "$SERVICE"
    assert_success
    # The prune must never touch named data volumes.
    run grep -F -- '--volumes' "$SERVICE"
    assert_failure
    run grep -F 'OnCalendar=Sun 05:00' "$TIMER"
    assert_success
    run grep -F 'Persistent=true' "$TIMER"
    assert_success
    assert_stub_call '^sudo systemctl daemon-reload$'
    assert_stub_call '^sudo systemctl enable --now server-maintenance\.timer$'
}

@test "maintenance-timer bakes SERVER_MAINTENANCE_CALENDAR from the extras file" {
    printf 'SERVER_MAINTENANCE_CALENDAR="Mon 03:00"\n' >"$HOME/.server-extras"
    run bash "$MAINT_SCRIPT"
    assert_success
    run grep -F 'OnCalendar=Mon 03:00' "$TIMER"
    assert_success
}

@test "maintenance-timer re-run never rewrites existing units" {
    run bash "$MAINT_SCRIPT"
    assert_success
    run bash "$MAINT_SCRIPT"
    assert_success
    if [[ "$(grep -c '^sudo tee /etc/systemd/system/server-maintenance' "$STUB_CALL_LOG")" != 2 ]]; then
        fail "unit files were rewritten on the second run"
    fi
}
