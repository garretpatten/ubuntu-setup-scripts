#!/usr/bin/env bats
# Unit tests for src/scripts/config/server/reboot-window.sh: unit writes,
# SERVER_REBOOT_TIME sourcing/validation, idempotent re-runs, and the
# generated runtime guard's defer matrix (issue #113).
# shellcheck disable=SC2030,SC2031

setup() {
    load ../../helpers/setup
    common_setup
    REBOOT_SCRIPT="$REAL_SCRIPTS_DIR/config/server/reboot-window.sh"
    FAKE_ROOT="$SANDBOX/fake-root"
    export SUDO_SANDBOX_ROOT="$FAKE_ROOT"
    GUARD="$FAKE_ROOT/usr/local/sbin/server-reboot-window"
    SERVICE="$FAKE_ROOT/etc/systemd/system/reboot-window.service"
    TIMER="$FAKE_ROOT/etc/systemd/system/reboot-window.timer"
    EXTRAS="$HOME/.server-extras"
    mkdir -p "$FAKE_ROOT/usr/local/sbin" "$FAKE_ROOT/etc/systemd/system"
}

teardown() {
    common_teardown
}

# systemctl stub for the runtime guard: is-active honors
# SYSTEMCTL_IS_ACTIVE_RC (default 1 = inactive); everything else succeeds.
make_systemctl_stub() {
    mkdir -p "$SANDBOX/bin"
    cat >"$SANDBOX/bin/systemctl" <<'STUB'
#!/bin/bash
echo "systemctl $*" >>"${STUB_CALL_LOG:-/dev/null}"
if [[ "$1" == "is-active" ]]; then
    exit "${SYSTEMCTL_IS_ACTIVE_RC:-1}"
fi
exit 0
STUB
    chmod +x "$SANDBOX/bin/systemctl"
}

@test "reboot-window writes the guard, service, and timer and enables the timer" {
    run bash "$REBOOT_SCRIPT"
    assert_success
    assert_file_exists "$GUARD"
    assert_file_exists "$SERVICE"
    assert_file_exists "$TIMER"
    run grep -F 'OnCalendar=*-*-* 04:30:00' "$TIMER"
    assert_success
    run grep -F 'Persistent=false' "$TIMER"
    assert_success
    run grep -F 'ExecStart=/usr/local/sbin/server-reboot-window' "$SERVICE"
    assert_success
    # The runtime guard re-reads the provisioning user's extras file.
    run grep -F ". \"$EXTRAS\"" "$GUARD"
    assert_success
    # shellcheck disable=SC2016  # literal guard content, not expansion
    run grep -F 'SERVER_PROTECTED_UNITS="${SERVER_PROTECTED_UNITS:-}"' "$GUARD"
    assert_success
    # shellcheck disable=SC2016  # literal guard content, not expansion
    run grep -F 'SERVER_BUSY_LOCKS="${SERVER_BUSY_LOCKS:-}"' "$GUARD"
    assert_success
    assert_stub_call '^sudo install -m 755 .* /usr/local/sbin/server-reboot-window$'
    assert_stub_call '^sudo systemctl daemon-reload$'
    assert_stub_call '^sudo systemctl enable --now reboot-window\.timer$'
}

@test "reboot-window bakes SERVER_REBOOT_TIME from the extras file" {
    printf 'SERVER_REBOOT_TIME="05:15"\n' >"$EXTRAS"
    run bash "$REBOOT_SCRIPT"
    assert_success
    run grep -F 'OnCalendar=*-*-* 05:15:00' "$TIMER"
    assert_success
}

@test "reboot-window falls back to 04:30 on an invalid SERVER_REBOOT_TIME" {
    export SERVER_REBOOT_TIME="25:99"
    run bash "$REBOOT_SCRIPT"
    assert_success
    assert_output --partial 'WARN: invalid SERVER_REBOOT_TIME'
    run grep -F 'OnCalendar=*-*-* 04:30:00' "$TIMER"
    assert_success
}

@test "reboot-window re-run never rewrites existing files" {
    run bash "$REBOOT_SCRIPT"
    assert_success
    run bash "$REBOOT_SCRIPT"
    assert_success
    if [[ "$(grep -c '^sudo install -m 755 ' "$STUB_CALL_LOG")" != 1 ]]; then
        fail "the runtime guard was written more than once"
    fi
    if [[ "$(grep -c '^sudo tee /etc/systemd/system/reboot-window' "$STUB_CALL_LOG")" != 2 ]]; then
        fail "unit files were rewritten on the second run"
    fi
}

@test "guard reboots when a reboot is required and nothing is protected" {
    make_systemctl_stub
    run bash "$REBOOT_SCRIPT"
    assert_success
    flag="$SANDBOX/reboot-required"
    printf 'reboot required\n' >"$flag"
    run env \
        PATH="$SANDBOX/bin:$TESTS_DIR/stubs:/usr/bin:/bin" \
        SERVER_REBOOT_REQUIRED_FILE="$flag" \
        bash "$GUARD"
    assert_success
    assert_stub_call '^systemctl reboot$'
}

@test "guard does nothing without a reboot-required flag" {
    make_systemctl_stub
    run bash "$REBOOT_SCRIPT"
    assert_success
    # Sandbox the flag check: the host may genuinely have
    # /run/reboot-required, and the guard must consult only the test file.
    run env PATH="$SANDBOX/bin:$TESTS_DIR/stubs:/usr/bin:/bin" \
        SERVER_REBOOT_REQUIRED_FILE="$SANDBOX/no-such-flag" bash "$GUARD"
    assert_success
    refute_stub_call '^systemctl reboot$'
}

@test "guard defers while a protected unit is active" {
    make_systemctl_stub
    run bash "$REBOOT_SCRIPT"
    assert_success
    flag="$SANDBOX/reboot-required"
    printf 'reboot required\n' >"$flag"
    run env \
        PATH="$SANDBOX/bin:$TESTS_DIR/stubs:/usr/bin:/bin" \
        SERVER_REBOOT_REQUIRED_FILE="$flag" \
        SERVER_PROTECTED_UNITS="backup-manager.service" \
        SYSTEMCTL_IS_ACTIVE_RC=0 \
        bash "$GUARD"
    assert_success
    assert_output --partial 'protected unit active: backup-manager.service'
    refute_stub_call '^systemctl reboot$'
}

@test "guard defers while a busy lock is held" {
    make_systemctl_stub
    run bash "$REBOOT_SCRIPT"
    assert_success
    flag="$SANDBOX/reboot-required"
    printf 'reboot required\n' >"$flag"
    lock="$SANDBOX/busy.lock"
    printf 'lock\n' >"$lock"
    flock "$lock" sleep 5 &
    holder=$!
    run env \
        PATH="$SANDBOX/bin:$TESTS_DIR/stubs:/usr/bin:/bin" \
        SERVER_REBOOT_REQUIRED_FILE="$flag" \
        SERVER_BUSY_LOCKS="$lock" \
        bash "$GUARD"
    assert_success
    assert_output --partial "busy lock held: $lock"
    refute_stub_call '^systemctl reboot$'
    kill "$holder" 2>/dev/null || true
    wait "$holder" 2>/dev/null || true
}
