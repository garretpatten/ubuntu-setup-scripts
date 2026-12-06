#!/usr/bin/env bats
# Unit tests for src/scripts/config/server/opencode-gmail-mcp.sh.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../../helpers/setup
    common_setup
    # The host environment exports XDG_CONFIG_HOME; the sandbox must not
    # see it (this script only needs sudo, but stay consistent).
    unset XDG_CONFIG_HOME
    SCRIPT="$REAL_SCRIPTS_DIR/config/server/opencode-gmail-mcp.sh"
    FAKE_ROOT="$SANDBOX/fake-root"
    export SUDO_SANDBOX_ROOT="$FAKE_ROOT"
    TARGET="$FAKE_ROOT/etc/opencode/opencode.jsonc"
    mkdir -p "$FAKE_ROOT/etc"
}

teardown() {
    common_teardown
}

@test "opencode-gmail-mcp installs the system config with the gmail server" {
    run bash "$SCRIPT"
    assert_success
    assert_file_exists "$TARGET"
    run grep -F 'gmailmcp.googleapis.com' "$TARGET"
    assert_success
    run jq -e '.mcp.servers.gmail.oauth.client_id == "{env:GOOGLE_OAUTH_CLIENT_ID}"' \
        "$TARGET"
    assert_success
    run grep -F 'gmail_send_message' "$TARGET"
    assert_success
}

@test "opencode-gmail-mcp re-run never rewrites the config" {
    run bash "$SCRIPT"
    assert_success
    cp "$TARGET" "$SANDBOX/first"
    run bash "$SCRIPT"
    assert_success
    run diff "$SANDBOX/first" "$TARGET"
    assert_success
}

@test "opencode-gmail-mcp reports an existing config without the gmail server" {
    mkdir -p "$FAKE_ROOT/etc/opencode"
    printf '{\n  "mcp": { "servers": {} }\n}\n' >"$TARGET"
    run bash "$SCRIPT"
    assert_success
    assert_output --partial 'not merging'
    # The unrelated file is left untouched.
    run grep -cF 'gmailmcp' "$TARGET"
    assert_output 0
}

@test "opencode-gmail-mcp skips cleanly when sudo is unavailable" {
    run bash -c '
        command() {
            if [[ "$1" == "-v" && "$2" == "sudo" ]]; then
                return 1
            fi
            builtin command "$@"
        }
        source "$1"
    ' _ "$SCRIPT"
    assert_success
    assert_file_not_exists "$TARGET"
}
