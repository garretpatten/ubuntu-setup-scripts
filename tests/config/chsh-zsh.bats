#!/usr/bin/env bats
# Unit tests for src/scripts/config/shell/chsh-zsh.sh: the login shell must
# be changed for the provisioning user — chsh under sudo without a user
# operand changes root's shell, not the user's — and the script must not run
# chsh when the passwd entry is already zsh or the interactive zsh probe
# fails. Uses the chsh/getent stubs and a fake zsh binary.
# shellcheck disable=SC2030,SC2031

setup() {
    load ../helpers/setup
    common_setup
    CHSH_SCRIPT="$REAL_SCRIPTS_DIR/config/shell/chsh-zsh.sh"
    mkdir -p "$SANDBOX/bin"
    # Fake zsh: the login probe only needs it executable and exiting cleanly.
    # It must be on PATH ahead of the host's zsh because the script resolves
    # the binary with command -v.
    printf '#!/bin/sh\nexit 0\n' >"$SANDBOX/bin/zsh"
    chmod +x "$SANDBOX/bin/zsh"
    export PATH="$SANDBOX/bin:$PATH"
}

teardown() {
    common_teardown
}

@test "chsh-zsh sets the login shell for the provisioning user" {
    GETENT_PASSWD_SHELL=/bin/bash
    export GETENT_PASSWD_SHELL
    run bash "$CHSH_SCRIPT"
    assert_success
    # Regression: the user operand must be present, or sudo chsh changes
    # root's shell instead of the provisioning user's.
    assert_stub_call "^sudo -n chsh -s .*/zsh $(id -un)\$"
    assert_stub_call "^chsh -s .*/zsh $(id -un)\$"
}

@test "chsh-zsh does not run chsh when the login shell is already zsh" {
    GETENT_PASSWD_SHELL="$SANDBOX/bin/zsh"
    export GETENT_PASSWD_SHELL
    run bash "$CHSH_SCRIPT"
    assert_success
    refute_stub_call '^sudo .*chsh '
    refute_stub_call '^chsh '
}

@test "chsh-zsh does not run chsh when the zsh login probe fails" {
    GETENT_PASSWD_SHELL=/bin/bash
    TIMEOUT_STUB_RC=1
    export GETENT_PASSWD_SHELL TIMEOUT_STUB_RC
    run bash "$CHSH_SCRIPT"
    assert_success
    refute_stub_call '^sudo .*chsh '
    refute_stub_call '^chsh '
}
