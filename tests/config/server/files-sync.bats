#!/usr/bin/env bats
# Unit tests for src/scripts/config/server/files-sync.sh (systemd user
# timer provisioning for the weekly Files Sync): unit and launcher
# writes, the calendar bake-in from ~/.server-extras, idempotent
# re-runs, and exec-bit repair. Mirrors the projects-sync tests.

setup() {
    load ../../helpers/setup
    common_setup
    # Point XDG paths into the sandbox so the leaf never touches the real
    # ~/.config (the parent shell may export an absolute XDG_CONFIG_HOME).
    export XDG_CONFIG_HOME="$HOME/.config"
    SYNC_SCRIPT="$REAL_SCRIPTS_DIR/config/server/files-sync.sh"
    UNITS_DIR="$HOME/.config/systemd/user"
    SERVICE="$UNITS_DIR/files-sync.service"
    TIMER="$UNITS_DIR/files-sync.timer"
    LAUNCHER="$HOME/.local/bin/files-sync"
}

teardown() {
    common_teardown
}

@test "files-sync writes the launcher and the Sunday catch-up timer" {
    SETUP_REPO_ROOT="$SANDBOX/setup-root" run bash "$SYNC_SCRIPT"
    assert_success
    assert_file_exists "$SERVICE"
    assert_file_exists "$TIMER"
    assert_file_exists "$LAUNCHER"
    run test -x "$LAUNCHER"
    assert_success
    run grep -F 'Type=oneshot' "$SERVICE"
    assert_success
    run grep -F 'ExecStart=%h/.local/bin/files-sync' "$SERVICE"
    assert_success
    run grep -F 'OnCalendar=Sun 11:00' "$TIMER"
    assert_success
    run grep -F 'Persistent=true' "$TIMER"
    assert_success
    run grep -F 'WantedBy=timers.target' "$TIMER"
    assert_success
    # The launcher runs the repo's sync job with the baked repo root and
    # re-reads ~/.server-extras so runtime knobs apply without
    # re-provisioning. The needle strings stay literal ($SETUP_ROOT/$HOME
    # expand at runtime).
    run grep -F "SETUP_ROOT=\"$SANDBOX/setup-root\"" "$LAUNCHER"
    assert_success
    # shellcheck disable=SC2016
    run grep -F '"$SETUP_ROOT/src/scripts/lib/files-sync.sh"' "$LAUNCHER"
    assert_success
    # shellcheck disable=SC2016
    run grep -F '"$HOME/.server-extras"' "$LAUNCHER"
    assert_success
    # shellcheck disable=SC2016
    run grep -F 'files_sync "$@"' "$LAUNCHER"
    assert_success
    # The fallback path survives a moved or re-cloned provisioning repo.
    # shellcheck disable=SC2016
    run grep -F '$HOME/Projects/ubuntu-setup-scripts' "$LAUNCHER"
    assert_success
    assert_stub_call '^systemctl --user daemon-reload$'
    assert_stub_call '^systemctl --user enable --now files-sync\.timer$'
}

@test "files-sync bakes FILES_SYNC_CALENDAR from the extras file" {
    printf 'FILES_SYNC_CALENDAR="Mon 03:00"\n' >"$HOME/.server-extras"
    SETUP_REPO_ROOT="$SANDBOX/setup-root" run bash "$SYNC_SCRIPT"
    assert_success
    run grep -F 'OnCalendar=Mon 03:00' "$TIMER"
    assert_success
}

@test "files-sync re-run never rewrites existing files" {
    SETUP_REPO_ROOT="$SANDBOX/setup-root" run bash "$SYNC_SCRIPT"
    assert_success
    printf '# admin edit\n' >>"$SERVICE"
    printf '# admin edit\n' >>"$TIMER"
    printf '# admin edit\n' >>"$LAUNCHER"

    SETUP_REPO_ROOT="$SANDBOX/other-root" run bash "$SYNC_SCRIPT"
    assert_success
    assert_file_contains "$SERVICE" '# admin edit'
    assert_file_contains "$TIMER" '# admin edit'
    assert_file_contains "$LAUNCHER" '# admin edit'
    run grep -F "$SANDBOX/other-root" "$LAUNCHER"
    assert_failure
}

@test "files-sync repairs a launcher that lost its executable bit" {
    SETUP_REPO_ROOT="$SANDBOX/setup-root" run bash "$SYNC_SCRIPT"
    assert_success
    chmod 644 "$LAUNCHER"

    SETUP_REPO_ROOT="$SANDBOX/setup-root" run bash "$SYNC_SCRIPT"
    assert_success
    run test -x "$LAUNCHER"
    assert_success
}
