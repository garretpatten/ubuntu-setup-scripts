#!/usr/bin/env bats
# Unit tests for src/scripts/config/server/opencode-service.sh.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../../helpers/setup
    common_setup
    # The host environment exports XDG_CONFIG_HOME and the OpenCode
    # service credentials; the sandbox must not see either.
    unset XDG_CONFIG_HOME GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET \
        GITHUB_PERSONAL_ACCESS_TOKEN
    SCRIPT="$REAL_SCRIPTS_DIR/config/server/opencode-service.sh"
    UNIT="$HOME/.config/systemd/user/opencode.service"
    SERVICE_JSON="$HOME/.config/opencode/service.json"
    export OPENCODE_STUB_SERVICE_JSON="$SERVICE_JSON"
    {
        printf 'export GOOGLE_OAUTH_CLIENT_ID="test-client-id"\n'
        printf 'export GOOGLE_OAUTH_CLIENT_SECRET="test-secret"\n'
        printf 'export GITHUB_PERSONAL_ACCESS_TOKEN="test-pat"\n'
    } >"$HOME/.local_extras"
}

teardown() {
    common_teardown
}

@test "opencode-service writes the unit, persists credentials, enables, and lingers" {
    run bash "$SCRIPT"
    assert_success
    assert_file_exists "$UNIT"
    run grep -F 'serve --service' "$UNIT"
    assert_success
    run grep -F 'Restart=on-failure' "$UNIT"
    assert_success
    # Credentials sourced from ~/.local_extras are persisted via service
    # set env: one call per missing variable, values never printed.
    run grep -cF 'opencode service set env' "$STUB_CALL_LOG"
    assert_output 3
    # Values are redirected to the service config, never printed.
    refute_output --partial 'test-client-id'
    run jq -e '.env.GOOGLE_OAUTH_CLIENT_ID == "test-client-id"' "$SERVICE_JSON"
    assert_success
    run jq -e '.env.GITHUB_PERSONAL_ACCESS_TOKEN == "test-pat"' "$SERVICE_JSON"
    assert_success
    run grep -F 'systemctl --user enable --now opencode.service' "$STUB_CALL_LOG"
    assert_success
    run grep -F 'loginctl enable-linger' "$STUB_CALL_LOG"
    assert_success
}

@test "opencode-service stops a manual daemon when the unit is not active" {
    SYSTEMCTL_IS_ACTIVE_FAIL=1 run bash "$SCRIPT"
    assert_success
    assert_stub_call 'opencode service stop'
    assert_stub_call 'systemctl --user enable --now opencode.service'
}

@test "opencode-service re-run never re-persists credentials" {
    run bash "$SCRIPT"
    assert_success
    run bash "$SCRIPT"
    assert_success
    # The second run finds every variable already in service.json.
    run grep -cF 'opencode service set env' "$STUB_CALL_LOG"
    assert_output 3
}

@test "opencode-service bakes OPENCODE_BIN into the unit" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/bash\nexit 0\n' >"$SANDBOX/bin/opencode"
    chmod +x "$SANDBOX/bin/opencode"
    OPENCODE_BIN="$SANDBOX/bin/opencode" run bash "$SCRIPT"
    assert_success
    run grep -F "ExecStart=$SANDBOX/bin/opencode serve --service" "$UNIT"
    assert_success
}

@test "opencode-service skips cleanly when systemctl is unavailable" {
    # hide_binary overrides `command` in this process only, so source the
    # script here instead of running it as a child.
    run bash -c '
        command() {
            if [[ "$1" == "-v" && "$2" == "systemctl" ]]; then
                return 1
            fi
            builtin command "$@"
        }
        source "$1"
    ' _ "$SCRIPT"
    assert_success
    assert_file_not_exists "$UNIT"
}

@test "opencode-service skips cleanly when opencode is not installed" {
    run bash -c '
        command() {
            if [[ "$1" == "-v" && "$2" == "opencode" ]]; then
                return 1
            fi
            builtin command "$@"
        }
        source "$1"
    ' _ "$SCRIPT"
    assert_success
    assert_file_not_exists "$UNIT"
}

@test "opencode-service provisions the reconcile helper, units, and timer" {
    run bash "$SCRIPT"
    assert_success
    HELPER="$HOME/.local/bin/opencode-reconcile"
    RSERVICE="$HOME/.config/systemd/user/opencode-reconcile.service"
    RTIMER="$HOME/.config/systemd/user/opencode-reconcile.timer"
    assert_file_exists "$HELPER"
    assert_file_executable "$HELPER"
    assert_file_exists "$RSERVICE"
    assert_file_exists "$RTIMER"
    run grep -F "ExecStart=$HELPER" "$RSERVICE"
    assert_success
    run grep -F 'OnUnitActiveSec=15min' "$RTIMER"
    assert_success
    # The helper applies the reconcile the Automation Health finding
    # hints at: stop the detached daemon, then start the unit.
    run grep -F 'opencode service stop' "$HELPER"
    assert_success
    run grep -F 'systemctl --user start' "$HELPER"
    assert_success
    run grep -F 'systemctl --user enable --now opencode-reconcile.timer' "$STUB_CALL_LOG"
    assert_success
}

@test "opencode-service never rewrites an existing reconcile helper" {
    run bash "$SCRIPT"
    assert_success
    HELPER="$HOME/.local/bin/opencode-reconcile"
    printf '\n# admin marker\n' >>"$HELPER"
    run bash "$SCRIPT"
    assert_success
    run grep -F '# admin marker' "$HELPER"
    assert_success
}

@test "opencode-reconcile exits without stopping a daemon when the unit is active" {
    run bash "$SCRIPT"
    assert_success
    run bash "$HOME/.local/bin/opencode-reconcile"
    assert_success
    refute_stub_call 'opencode service stop'
}

@test "opencode-reconcile stops a detached daemon and starts the unit" {
    run bash "$SCRIPT"
    assert_success
    # No service.json registration and no processes matched (the pgrep
    # stub matches nothing): proceed with the reconcile.
    SYSTEMCTL_IS_ACTIVE_FAIL=1 run bash "$HOME/.local/bin/opencode-reconcile"
    assert_success
    assert_stub_call 'opencode service stop'
    assert_stub_call 'systemctl --user start opencode.service'
}

@test "opencode-reconcile waits when the registered daemon is young" {
    run bash "$SCRIPT"
    assert_success
    # A live daemon started moments ago (the CLI auto-start race, or a
    # future `serve --service` that backgrounds itself) must not be
    # killed: the guard skips and the next fire retries.
    mkdir -p "$HOME/.local/state/opencode"
    sleep 300 &
    young_pid=$!
    jq -n --argjson pid "$young_pid" '{pid: $pid}' \
        >"$HOME/.local/state/opencode/service.json"
    SYSTEMCTL_IS_ACTIVE_FAIL=1 run bash "$HOME/.local/bin/opencode-reconcile"
    assert_success
    refute_stub_call 'opencode service stop'
    kill "$young_pid" 2>/dev/null || true
}

@test "opencode-reconcile waits while opencode clients are running" {
    run bash "$SCRIPT"
    assert_success
    # A registered daemon plus a live client (a headless run or an open
    # TUI) would lose the client's session if the daemon stopped under
    # it: skip and let the next fire retry when the machine is quiet.
    mkdir -p "$HOME/.local/state/opencode"
    jq -n '{pid: 4100}' >"$HOME/.local/state/opencode/service.json"
    PGREP_STUB_PIDS="4100 5100" SYSTEMCTL_IS_ACTIVE_FAIL=1 \
        run bash "$HOME/.local/bin/opencode-reconcile"
    assert_success
    refute_stub_call 'opencode service stop'
}

@test "opencode-reconcile proceeds when the registration is stale" {
    run bash "$SCRIPT"
    assert_success
    # The registered daemon is gone (a client could have crashed while
    # holding the registration): stop to clear it, then start the unit.
    mkdir -p "$HOME/.local/state/opencode"
    jq -n '{pid: 4100}' >"$HOME/.local/state/opencode/service.json"
    SYSTEMCTL_IS_ACTIVE_FAIL=1 run bash "$HOME/.local/bin/opencode-reconcile"
    assert_success
    assert_stub_call 'opencode service stop'
    assert_stub_call 'systemctl --user start opencode.service'
}
