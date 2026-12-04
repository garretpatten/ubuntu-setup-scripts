#!/usr/bin/env bats
# Unit tests for install/apps/flathub.sh. The remote is added from a
# locally downloaded .flatpakrepo because flatpak's own HTTP client can
# hit a redirect loop fetching the URL (seen on CI runners); the direct
# flatpak URL is the fallback, and a total failure is loud so the install
# log explains the validation failure. Uses the sandboxed sudo/curl/flatpak
# stubs.
# shellcheck disable=SC2016

setup() {
    load ../helpers/setup
    common_setup
    TOOLBOX="$SANDBOX/toolbox"
    mkdir -p "$TOOLBOX"
    local tool
    for tool in bash cat grep mktemp rm sort sleep; do
        ln -s "$(command -v "$tool")" "$TOOLBOX/$tool"
    done
    FLATPAK_STUB_STATE="$SANDBOX/flatpak-remotes"
    : >"$FLATPAK_STUB_STATE"
    export FLATPAK_STUB_STATE
}

teardown() {
    common_teardown
}

run_flathub() {
    run env PATH="$TESTS_DIR/stubs:$TOOLBOX" \
        bash "$REAL_SCRIPTS_DIR/install/apps/flathub.sh"
}

@test 'adds the flathub remote from a local .flatpakrepo download' {
    run_flathub
    assert_success
    assert_stub_call 'curl .*flathub\.flatpakrepo.* -o'
    assert_stub_call 'sudo flatpak remote-add .* --from flathub'
    assert_file_contains "$FLATPAK_STUB_STATE" flathub
    # The direct URL stays a fallback only; it is not used on success.
    refute_stub_call 'sudo flatpak remote-add --if-not-exists flathub https://'
}

@test 'falls back to the direct flatpak URL when the download fails' {
    CURL_STUB_MODE=fail run_flathub
    assert_success
    assert_stub_call 'sudo flatpak remote-add --if-not-exists flathub https://flathub\.org/repo/flathub\.flatpakrepo'
    assert_file_contains "$FLATPAK_STUB_STATE" flathub
}

@test 'exits non-zero when the remote cannot be added at all' {
    CURL_STUB_MODE=fail FLATPAK_STUB_REMOTE_ADD_RC=1 run_flathub
    assert_failure
    assert_output --partial 'ERROR: the flathub remote could not be added'
    assert_file_empty "$FLATPAK_STUB_STATE"
}
