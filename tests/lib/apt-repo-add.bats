#!/usr/bin/env bats
# Unit tests for src/scripts/lib/apt-repo-add.sh.
# shellcheck disable=SC2030,SC2031,SC2032,SC2329

setup() {
    load ../helpers/setup
    common_setup
    # shellcheck source=../../src/scripts/lib/apt-repo-add.sh
    source "$REAL_SCRIPTS_DIR/lib/apt-repo-add.sh"
    KEYRING_DIR="$SANDBOX/keyrings"
    LIST_DIR="$SANDBOX/lists"
    mkdir -p "$KEYRING_DIR" "$LIST_DIR"
    # Keep the lib's keyring [[ -f ]] checks inside the sandbox even on
    # machines where /etc/apt/keyrings is already provisioned.
    export APT_KEYRINGS_DIR="$KEYRING_DIR"
}

teardown() {
    common_teardown
}

@test "expand_repo_deb_line replaces ARCH and CODENAME" {
    DPKG_ARCH=arm64 LSB_CODENAME=jammy
    export DPKG_ARCH LSB_CODENAME
    run expand_repo_deb_line "deb [arch=ARCH] https://example.com/ CODENAME main"
    assert_success
    assert_output "deb [arch=arm64] https://example.com/ jammy main"
}

@test "expand_repo_deb_line leaves other text alone" {
    run expand_repo_deb_line "deb https://example.com/ stable main"
    assert_success
    assert_output "deb https://example.com/ stable main"
}

@test "add_repo_keyring_from_curl writes the keyring when it is missing" {
    local keyring="$KEYRING_DIR/example.gpg"
    CURL_STUB_BODY="-----BEGIN PGP PUBLIC KEY BLOCK-----"
    export CURL_STUB_BODY
    run add_repo_keyring_from_curl "https://example.com/key.gpg" "$keyring"
    assert_success
    assert_file_exists "$keyring"
    assert_file_contains "$keyring" "stub-keyring"
    assert_stub_call 'curl .*-fsSL https://example.com/key.gpg'
    assert_stub_call 'sudo gpg --dearmor -o '
}

@test "add_repo_keyring_from_curl is idempotent when the keyring exists" {
    local keyring="$KEYRING_DIR/example.gpg"
    printf 'existing\n' >"$keyring"
    run add_repo_keyring_from_curl "https://example.com/key.gpg" "$keyring"
    assert_success
    assert_file_contains "$keyring" "existing"
    refute_stub_call '^curl '
    refute_stub_call '^gpg '
}

@test "add_repo_keyring_from_wget writes the keyring when it is missing" {
    local keyring="$KEYRING_DIR/example.gpg"
    run add_repo_keyring_from_wget "https://example.com/key.asc" "$keyring"
    assert_success
    assert_file_exists "$keyring"
    assert_file_contains "$keyring" "stub-keyring"
    assert_stub_call 'wget .*https://example.com/key.asc'
}

@test "add_repo_keyring_from_wget is idempotent when the keyring exists" {
    local keyring="$KEYRING_DIR/example.gpg"
    printf 'existing\n' >"$keyring"
    run add_repo_keyring_from_wget "https://example.com/key.asc" "$keyring"
    assert_success
    assert_file_contains "$keyring" "existing"
    refute_stub_call '^wget '
}

@test "add_repo_list_if_missing writes the list when it is missing" {
    local list="$LIST_DIR/example.list"
    run add_repo_list_if_missing "$list" "example.com" "deb https://example.com/ stable main"
    assert_success
    assert_file_exists "$list"
    assert_file_contains "$list" "deb https://example.com/ stable main"
    assert_stub_call '^sudo tee '
}

@test "add_repo_list_if_missing is idempotent when the pattern is present" {
    local list="$LIST_DIR/example.list"
    printf 'deb https://example.com/ stable main\n' >"$list"
    run add_repo_list_if_missing "$list" "example.com" "deb https://example.com/ other"
    assert_success
    assert_file_contains "$list" "stable main"
    run grep -F "other" "$list"
    assert_failure
    refute_stub_call '^sudo tee '
}

@test "add_repo_list_if_missing writes when the file exists but the pattern does not" {
    local list="$LIST_DIR/example.list"
    printf 'deb https://other.example/ stable main\n' >"$list"
    run add_repo_list_if_missing "$list" "example.com" "deb https://example.com/ stable main"
    assert_success
    assert_file_contains "$list" "deb https://example.com/ stable main"
}

@test "setup_repo_from_manifest_line repo kind adds a keyring and list" {
    local keyring="$KEYRING_DIR/tool.gpg"
    local list="$LIST_DIR/tool.list"
    DPKG_ARCH=amd64 LSB_CODENAME=noble
    export DPKG_ARCH LSB_CODENAME
    run setup_repo_from_manifest_line repo \
        "https://example.com/key.gpg" \
        "$keyring" \
        "$list" \
        "packages.example.com" \
        "deb [arch=ARCH] https://packages.example.com/ CODENAME main"
    assert_success
    assert_file_exists "$keyring"
    assert_file_contains "$list" "deb \[arch=amd64\] https://packages.example.com/ noble main"
}

@test "setup_repo_from_manifest_line wget kind adds a keyring and list" {
    local keyring="$KEYRING_DIR/tool.gpg"
    local list="$LIST_DIR/tool.list"
    run setup_repo_from_manifest_line wget \
        "https://example.com/key.asc" \
        "$keyring" \
        "$list" \
        "example.com" \
        "deb https://example.com/ stable main"
    assert_success
    assert_file_exists "$keyring"
    assert_file_contains "$list" "deb https://example.com/ stable main"
    assert_stub_call '^wget '
}

@test "setup_repo_from_manifest_line bruno kind calls setup_bruno_repo" {
    setup_bruno_repo() { echo "bruno-called"; }
    run setup_repo_from_manifest_line bruno
    assert_success
    assert_output "bruno-called"
}

@test "setup_repo_from_manifest_line nodesource kind calls setup_nodesource_repo" {
    setup_nodesource_repo() { echo "nodesource-called"; }
    run setup_repo_from_manifest_line nodesource
    assert_success
    assert_output "nodesource-called"
}

@test "setup_bruno_repo no-ops when bruno is already on PATH" {
    mkdir -p "$SANDBOX/bin"
    cat >"$SANDBOX/bin/bruno" <<'STUB'
#!/bin/bash
exit 0
STUB
    command chmod +x "$SANDBOX/bin/bruno"
    PATH="$SANDBOX/bin:$PATH"
    run setup_bruno_repo
    assert_success
    refute_stub_call '^curl '
    refute_stub_call '^sudo '
}

@test "setup_nodesource_repo adds the NodeSource keyring and list via helpers" {
    sudo() { echo "sudo $*" >>"$STUB_CALL_LOG"; }
    add_repo_keyring_from_curl() { echo "keyring $*" >>"$STUB_CALL_LOG"; }
    add_repo_list_if_missing() { echo "list $*" >>"$STUB_CALL_LOG"; }
    run setup_nodesource_repo
    assert_success
    assert_stub_call "^sudo mkdir -p $KEYRING_DIR\$"
    assert_stub_call "keyring https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key $KEYRING_DIR/nodesource\.gpg"
    assert_stub_call 'list /etc/apt/sources.list.d/nodesource.list deb.nodesource.com/node_24.x'
}

@test "setup_bruno_repo adds the keyring and list when bruno is missing" {
    hide_binary bruno
    add_repo_list_if_missing() { echo "list $*" >>"$STUB_CALL_LOG"; }
    run setup_bruno_repo
    assert_success
    assert_file_exists "$KEYRING_DIR/bruno.gpg"
    assert_file_contains "$KEYRING_DIR/bruno.gpg" "stub-keyring"
    assert_stub_call 'curl .*-fsSL https://keyserver.ubuntu.com/'
    assert_stub_call "sudo gpg --dearmor -o $KEYRING_DIR/bruno\.gpg"
    assert_stub_call "sudo chmod 644 $KEYRING_DIR/bruno\.gpg"
    assert_stub_call 'list /etc/apt/sources.list.d/bruno.list debian.usebruno.com'
}

@test "setup_repo_from_manifest_line tailscale kind calls setup_tailscale_repo" {
    setup_tailscale_repo() { echo "tailscale-called"; }
    run setup_repo_from_manifest_line tailscale
    assert_success
    assert_output "tailscale-called"
}

@test "setup_tailscale_repo writes the already-dearmored keyring and list for the host codename" {
    export TAILSCALE_KEYRINGS_DIR="$KEYRING_DIR"
    export TAILSCALE_LIST_PATH="$LIST_DIR/tailscale.list"
    export LSB_CODENAME=noble
    CURL_STUB_BODY="tailscale-noble-asset"
    export CURL_STUB_BODY
    run setup_tailscale_repo
    assert_success
    assert_file_exists "$KEYRING_DIR/tailscale-archive-keyring.gpg"
    assert_file_contains "$KEYRING_DIR/tailscale-archive-keyring.gpg" "tailscale-noble-asset"
    assert_file_exists "$LIST_DIR/tailscale.list"
    assert_file_contains "$LIST_DIR/tailscale.list" "tailscale-noble-asset"
    assert_stub_call "sudo mkdir -p --mode=0755 $KEYRING_DIR"
    assert_stub_call 'curl .*-fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg'
    assert_stub_call 'curl .*-fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list'
    assert_stub_call "sudo install -m 644 .* $KEYRING_DIR/tailscale-archive-keyring.gpg"
    assert_stub_call "sudo install -m 644 .* $LIST_DIR/tailscale.list"
    refute_stub_call 'gpg --dearmor'
    refute_stub_call '^gpg '
    refute_stub_call 'tailscale up'
    refute_stub_call 'install.sh'
}

@test "setup_tailscale_repo uses the detected Ubuntu codename including resolute" {
    export TAILSCALE_KEYRINGS_DIR="$KEYRING_DIR"
    export TAILSCALE_LIST_PATH="$LIST_DIR/tailscale.list"
    export LSB_CODENAME=resolute
    run setup_tailscale_repo
    assert_success
    assert_stub_call 'curl .*-fsSL https://pkgs.tailscale.com/stable/ubuntu/resolute.noarmor.gpg'
    assert_stub_call 'curl .*-fsSL https://pkgs.tailscale.com/stable/ubuntu/resolute.tailscale-keyring.list'
}

@test "setup_tailscale_repo is idempotent when the keyring and list already exist" {
    export TAILSCALE_KEYRINGS_DIR="$KEYRING_DIR"
    export TAILSCALE_LIST_PATH="$LIST_DIR/tailscale.list"
    export LSB_CODENAME=noble
    printf 'existing-key\n' >"$KEYRING_DIR/tailscale-archive-keyring.gpg"
    printf 'deb [signed-by=/usr/share/keyrings/tailscale-archive-keyring.gpg] https://pkgs.tailscale.com/stable/ubuntu noble main\n' >"$LIST_DIR/tailscale.list"
    run setup_tailscale_repo
    assert_success
    assert_file_contains "$KEYRING_DIR/tailscale-archive-keyring.gpg" "existing-key"
    assert_file_contains "$LIST_DIR/tailscale.list" "pkgs.tailscale.com"
    refute_stub_call '^curl '
    refute_stub_call 'sudo install'
}

@test "setup_tailscale_repo skips when the Ubuntu codename cannot be detected" {
    export TAILSCALE_KEYRINGS_DIR="$KEYRING_DIR"
    export TAILSCALE_LIST_PATH="$LIST_DIR/tailscale.list"
    lsb_release() { return 1; }
    run setup_tailscale_repo
    assert_success
    assert_output --partial "could not detect Ubuntu codename"
    refute_stub_call '^curl '
    assert_file_not_exists "$KEYRING_DIR/tailscale-archive-keyring.gpg"
}
