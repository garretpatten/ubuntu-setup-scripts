#!/usr/bin/env bats
# Unit tests for src/scripts/config/server/ufw-tailscale.sh.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../../helpers/setup
    common_setup
    UFW_SCRIPT="$REAL_SCRIPTS_DIR/config/server/ufw-tailscale.sh"
}

teardown() {
    common_teardown
}

@test "ufw-tailscale skips cleanly when ufw is not on PATH" {
    local toolbox="$SANDBOX/toolbox"
    mkdir -p "$toolbox"
    ln -s "$(command -v bash)" "$toolbox/bash"
    run env PATH="$toolbox" bash "$UFW_SCRIPT"
    assert_success
    refute_stub_call 'ufw '
}

@test "ufw-tailscale allows inbound on tailscale0" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/sh\n' >"$SANDBOX/bin/ufw"
    chmod +x "$SANDBOX/bin/ufw"
    run env PATH="$SANDBOX/bin:$TESTS_DIR/stubs:/usr/bin:/bin" bash "$UFW_SCRIPT"
    assert_success
    # The sudo stub logs "$*" so quoting inside the invocation is lost.
    assert_stub_call '^sudo ufw allow in on tailscale0 comment tailscale$'
    assert_output ''
}
