#!/usr/bin/env bats
# Unit tests for the Tailscale post-install service helper.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../helpers/setup
    common_setup
}

teardown() {
    common_teardown
}

run_tailscaled_service() {
    local extra_path="${1:-}"
    run env PATH="${extra_path:+$extra_path:}$TESTS_DIR/stubs:$SANDBOX/bin:/usr/bin:/bin" \
        bash "$REAL_SCRIPTS_DIR/install/post-install/tailscaled-service.sh"
}

# A PATH without /usr/bin so the host's real tailscale binary cannot be
# found by `command -v tailscale` inside the script.
make_toolbox_path() {
    local toolbox="$SANDBOX/toolbox"
    mkdir -p "$toolbox"
    local tool
    for tool in bash sudo; do
        ln -sf "$(command -v "$tool")" "$toolbox/$tool"
    done
    printf '%s' "$toolbox"
}

@test "tailscaled-service no-ops when tailscale is not on PATH" {
    local toolbox
    toolbox="$(make_toolbox_path)"
    mkdir -p "$SANDBOX/bin"
    run env PATH="$toolbox" bash \
        "$REAL_SCRIPTS_DIR/install/post-install/tailscaled-service.sh"
    assert_success
    refute_stub_call 'systemctl'
    refute_stub_call 'tailscale up'
}

@test "tailscaled-service enables and starts tailscaled when tailscale is present" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/sh\n' >"$SANDBOX/bin/tailscale"
    chmod +x "$SANDBOX/bin/tailscale"
    run_tailscaled_service "$SANDBOX/bin"
    assert_success
    assert_stub_call '^sudo systemctl enable tailscaled$'
    assert_stub_call '^sudo systemctl start tailscaled$'
    refute_stub_call 'tailscale up'
    refute_stub_call 'auth login'
}
