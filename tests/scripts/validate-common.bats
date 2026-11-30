#!/usr/bin/env bats
# Unit tests for scripts/lib/validate-common.sh: the shared check helpers
# behind every validate-*.sh gate. A bug here can mask a broken install as
# a false green CI run, so the branching is asserted directly.
# shellcheck disable=SC2030,SC2031,SC2329

setup() {
    load ../helpers/setup
    common_setup
    # shellcheck source=../../scripts/lib/validate-common.sh
    source "$REPO_ROOT/scripts/lib/validate-common.sh"
}

teardown() {
    common_teardown
}

@test "section, pass, and fail print the summary lines" {
    run section Preflight
    assert_success
    assert_output --partial '== Preflight =='
    run pass curl /usr/bin/curl
    assert_success
    assert_output --regexp '^  ok  curl'
    run fail git 'not found'
    assert_success
    assert_output --regexp '^  FAIL git'
}

@test "check_command passes a PATH binary and fails a missing one" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/sh\n' >"$SANDBOX/bin/fake-tool"
    chmod +x "$SANDBOX/bin/fake-tool"
    PATH="$SANDBOX/bin:$PATH"
    check_command fake-tool fake-tool
    if [[ "$FAILURES" -ne 0 ]]; then
        fail "expected 0 failures, got $FAILURES"
    fi
    check_command missing-tool missing-tool
    if [[ "$FAILURES" -ne 1 ]]; then
        fail "expected 1 failure, got $FAILURES"
    fi
}

@test "check_version reports the first version line" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/sh\necho "fake 1.2.3"\n' >"$SANDBOX/bin/fake"
    printf '#!/bin/sh\necho broken; exit 3\n' >"$SANDBOX/bin/fake-broken"
    chmod +x "$SANDBOX/bin/fake" "$SANDBOX/bin/fake-broken"
    PATH="$SANDBOX/bin:$PATH"
    run check_version fake fake --version
    assert_success
    assert_output --regexp '^  ok  fake +fake 1\.2\.3$'
    check_version fake-broken fake-broken --version
    if [[ "$FAILURES" -ne 1 ]]; then
        fail "expected 1 failure, got $FAILURES"
    fi
}

@test "check_dpkg passes an installed package with its version" {
    dpkg() {
        echo "dpkg $*" >>"$STUB_CALL_LOG"
        printf 'Package: %s\nVersion: 2.0-1\n' "$2"
    }
    run check_dpkg unzip unzip
    assert_success
    assert_output --regexp '^  ok  unzip +2\.0-1$'
    if [[ "$FAILURES" -ne 0 ]]; then
        fail "expected 0 failures, got $FAILURES"
    fi
}

@test "check_dpkg fails a missing dpkg package" {
    dpkg() {
        echo "dpkg $*" >>"$STUB_CALL_LOG"
        return 1
    }
    check_dpkg unzip unzip
    if [[ "$FAILURES" -ne 1 ]]; then
        fail "expected 1 failure, got $FAILURES"
    fi
}

@test "check_path passes an existing path and fails a missing one" {
    printf 'x\n' >"$SANDBOX/exists"
    check_path marker "$SANDBOX/exists"
    if [[ "$FAILURES" -ne 0 ]]; then
        fail "expected 0 failures, got $FAILURES"
    fi
    check_path missing "$SANDBOX/no-such-path"
    if [[ "$FAILURES" -ne 1 ]]; then
        fail "expected 1 failure, got $FAILURES"
    fi
}

@test "check_gsetting compares exact gsettings reprs" {
    gsettings() {
        echo "gsettings $*" >>"$STUB_CALL_LOG"
        printf "'dark'\n"
    }
    check_gsetting color-scheme org.gnome.desktop.interface color-scheme "'dark'"
    if [[ "$FAILURES" -ne 0 ]]; then
        fail "expected 0 failures, got $FAILURES"
    fi
    check_gsetting color-scheme org.gnome.desktop.interface color-scheme "'light'"
    if [[ "$FAILURES" -ne 1 ]]; then
        fail "expected 1 failure, got $FAILURES"
    fi
}

@test "snap_installed detects installed snaps" {
    SNAP_LIST='firefox core'
    export SNAP_LIST
    run snap_installed firefox
    assert_success
    run snap_installed chromium
    assert_failure
}

@test "clone_root prefers ~/.dotfiles_path and defaults to the canonical clone" {
    run clone_root
    assert_success
    assert_output "$HOME/Projects/dotfiles"
    printf '%s\n' "$SANDBOX/clone" >"$HOME/.dotfiles_path"
    run clone_root
    assert_success
    assert_output "$SANDBOX/clone"
}

@test "check_clone_path accepts clone links and rejects outside or missing paths" {
    local clone="$SANDBOX/clone"
    mkdir -p "$clone/nvim"
    printf 'x\n' >"$clone/nvim/init.lua"
    mkdir -p "$HOME/.config-nvim-test"
    ln -s "$clone/nvim" "$HOME/.config-nvim-test/nvim"
    printf '%s\n' "$clone" >"$HOME/.dotfiles_path"

    check_clone_path dotfiles-nvim "$HOME/.config-nvim-test/nvim"
    if [[ "$FAILURES" -ne 0 ]]; then
        fail "expected 0 failures, got $FAILURES"
    fi

    printf 'outside\n' >"$SANDBOX/outside"
    ln -s "$SANDBOX/outside" "$HOME/.outside-link"
    check_clone_path outside "$HOME/.outside-link"
    if [[ "$FAILURES" -ne 1 ]]; then
        fail "expected 1 failure, got $FAILURES"
    fi

    check_clone_path nvim-missing "$HOME/.missing-path"
    if [[ "$FAILURES" -ne 2 ]]; then
        fail "expected 2 failures, got $FAILURES"
    fi
}

@test "finish_validation exits 0 when no check failed" {
    run finish_validation 'CLI installs'
    assert_success
    assert_output --partial 'CLI installs passed.'
}

@test "finish_validation exits 1 with the failure count" {
    FAILURES=2
    run finish_validation 'CLI installs'
    assert_failure
    assert_output --partial 'CLI installs failed: 2 check(s).'
}
