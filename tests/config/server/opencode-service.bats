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
