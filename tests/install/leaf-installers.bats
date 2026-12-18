#!/usr/bin/env bats
# Unit tests for the high-risk leaf installers that download from release
# URLs: lazygit, lazydocker, yazi, neovim (install/apps) and nvm
# (install/dev). Covers URL construction, tag resolution, download-failure
# handling, and install-dir/PATH logic, using the sandboxed sudo/curl stubs.
# shellcheck disable=SC2016,SC2030,SC2031

setup() {
    load ../helpers/setup
    common_setup
    # Whitelisted toolbox: only the core utilities the leaf scripts call
    # are visible. A plain /usr/bin:/bin PATH is not hermetic — this
    # machine has a real /usr/bin/yazi, for example, which would make the
    # scripts take their already-installed exits.
    TOOLBOX="$SANDBOX/toolbox"
    mkdir -p "$TOOLBOX"
    local tool
    # gzip: tar -xzf decompresses by exec'ing gzip.
    for tool in bash cp dirname gzip install ln rm tar uname unzip; do
        ln -s "$(command -v "$tool")" "$TOOLBOX/$tool"
    done
    LEAF_PATH="$TESTS_DIR/stubs:$TOOLBOX"
    FAKE_ROOT="$SANDBOX/fake-root"
    # Mirror the system dirs the installers write into; the sudo stub
    # rewrites /usr/local/bin, /opt, ... into FAKE_ROOT.
    mkdir -p "$FAKE_ROOT/usr/local/bin" "$FAKE_ROOT/opt"
}

teardown() {
    common_teardown
}

# Run a leaf script with the whitelisted PATH and the sudo sandbox root
# scoped to the child process, so host-installed tools stay invisible and
# nothing outside FAKE_ROOT is touched.
run_leaf() {
    local extra_path="${1:-}"
    local script="${!#}"
    if [[ -n "$extra_path" ]]; then
        run env PATH="$extra_path:$LEAF_PATH" SUDO_SANDBOX_ROOT="$FAKE_ROOT" \
            bash "$script"
    else
        run env PATH="$LEAF_PATH" SUDO_SANDBOX_ROOT="$FAKE_ROOT" bash "$script"
    fi
}

# Build a real gzipped tarball at $SANDBOX/$1.tar.gz containing the $1 tool.
make_binary_tarball() {
    printf '#!/bin/sh\necho stub-%s\n' "$1" >"$SANDBOX/$1"
    chmod +x "$SANDBOX/$1"
    tar -czf "$SANDBOX/$1.tar.gz" -C "$SANDBOX" "$1"
}

make_neovim_tarball() {
    local root="$SANDBOX/nvim-payload"
    rm -rf "$root"
    mkdir -p "$root/nvim-linux-x86_64/bin"
    printf '#!/bin/sh\n' >"$root/nvim-linux-x86_64/bin/nvim"
    tar -czf "$SANDBOX/nvim.tar.gz" -C "$root" nvim-linux-x86_64
}

make_yazi_zip() {
    local root="$SANDBOX/yazi-payload"
    local arch_dir="yazi-x86_64-unknown-linux-gnu"
    rm -rf "$root"
    mkdir -p "$root/$arch_dir"
    printf '#!/bin/sh\n' >"$root/$arch_dir/yazi"
    printf '#!/bin/sh\n' >"$root/$arch_dir/ya"
    (cd "$root" && zip -qr "$SANDBOX/yazi.zip" "$arch_dir")
}

# Mirror the installers' uname -m -> release-arch mapping.
release_arch() {
    case "$(uname -m)" in
    aarch64 | arm64) printf 'arm64' ;;
    *) printf 'x86_64' ;;
    esac
}

@test "lazygit exits 0 when lazygit is already on PATH" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/sh\n' >"$SANDBOX/bin/lazygit"
    chmod +x "$SANDBOX/bin/lazygit"
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/lazygit.sh"
    assert_success
    refute_stub_call '^curl '
}

@test "lazygit resolves the tag and installs the tarball binary" {
    make_binary_tarball lazygit
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/lazygit.tar.gz"
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/lazygit.sh"
    assert_success
    assert_file_exists "$FAKE_ROOT/usr/local/bin/lazygit"
    run test -x "$FAKE_ROOT/usr/local/bin/lazygit"
    assert_success
    assert_stub_call '^curl .*https://github\.com/jesseduffield/lazygit/releases/latest'
    assert_stub_call "curl .*releases/download/v1\.2\.3/lazygit_1\.2\.3_Linux_$(release_arch)\.tar\.gz"
    assert_stub_call '^sudo tar -C /usr/local/bin .*lazygit\.tar\.gz lazygit$'
}

@test "lazygit fails loudly when the release tag cannot be resolved" {
    export CURL_STUB_MODE=fail
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/lazygit.sh"
    assert_failure
    assert_output --partial 'could not resolve lazygit latest release'
}

@test "lazygit fails when the release tarball downloads empty" {
    export CURL_STUB_MODE=empty
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/lazygit.sh"
    assert_failure
    assert_output --partial 'WARNING: lazygit download failed'
    assert_file_not_exists "$TEMP_DIR/lazygit.tar.gz"
}

@test "lazygit refuses to run without TEMP_DIR" {
    run env -u TEMP_DIR PATH="$LEAF_PATH" \
        SUDO_SANDBOX_ROOT="$FAKE_ROOT" \
        bash "$REAL_SCRIPTS_DIR/install/apps/lazygit.sh"
    assert_failure
    assert_output --partial 'TEMP_DIR is not set'
}

@test "lazydocker exits 0 when lazydocker is already on PATH" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/sh\n' >"$SANDBOX/bin/lazydocker"
    chmod +x "$SANDBOX/bin/lazydocker"
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/lazydocker.sh"
    assert_success
    refute_stub_call '^curl '
}

@test "lazydocker resolves the tag and installs the tarball binary" {
    make_binary_tarball lazydocker
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/lazydocker.tar.gz"
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/lazydocker.sh"
    assert_success
    assert_file_exists "$FAKE_ROOT/usr/local/bin/lazydocker"
    assert_stub_call "curl .*releases/download/v1\.2\.3/lazydocker_1\.2\.3_Linux_$(release_arch)\.tar\.gz"
    assert_stub_call '^sudo tar -C /usr/local/bin .*lazydocker\.tar\.gz lazydocker$'
}

@test "lazydocker fails when the release tarball downloads empty" {
    export CURL_STUB_MODE=empty
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/lazydocker.sh"
    assert_failure
    assert_output --partial 'WARNING: lazydocker download failed'
}

@test "yazi exits 0 when yazi is already on PATH" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/sh\n' >"$SANDBOX/bin/yazi"
    chmod +x "$SANDBOX/bin/yazi"
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/yazi.sh"
    assert_success
    refute_stub_call '^curl '
}

@test "yazi downloads the release zip and installs yazi and ya" {
    make_yazi_zip
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/yazi.zip"
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/yazi.sh"
    assert_success
    assert_file_exists "$FAKE_ROOT/usr/local/bin/yazi"
    assert_file_exists "$FAKE_ROOT/usr/local/bin/ya"
    assert_stub_call "curl .*releases/latest/download/yazi-.*-unknown-linux-gnu\.zip"
    assert_stub_call '^sudo install -m 755 .*/usr/local/bin/yazi$'
    assert_stub_call '^sudo install -m 755 .*/usr/local/bin/ya$'
}

@test "yazi fails when the release zip downloads empty" {
    export CURL_STUB_MODE=empty
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/yazi.sh"
    assert_failure
    assert_output --partial 'WARNING: yazi download failed'
}

@test "neovim exits 0 when nvim is already on PATH" {
    mkdir -p "$SANDBOX/bin"
    printf '#!/bin/sh\n' >"$SANDBOX/bin/nvim"
    chmod +x "$SANDBOX/bin/nvim"
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/neovim.sh"
    assert_success
    refute_stub_call '^curl '
}

@test "neovim installs under /opt and links nvim into /usr/local/bin" {
    make_neovim_tarball
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/nvim.tar.gz"
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/neovim.sh"
    assert_success
    assert_file_exists "$FAKE_ROOT/opt/nvim-linux-x86_64/bin/nvim"
    assert_file_exists "$FAKE_ROOT/usr/local/bin/nvim"
    if [[ "$(readlink "$FAKE_ROOT/usr/local/bin/nvim")" != "$FAKE_ROOT/opt/nvim-linux-x86_64/bin/nvim" ]]; then
        fail "nvim link does not point into /opt"
    fi
    assert_stub_call "curl .*releases/latest/download/nvim-linux-$(release_arch)\.tar\.gz"
    # Idempotent re-install: the old /opt tree is removed first.
    assert_stub_call '^sudo rm -rf /opt/nvim-linux-x86_64$'
}

@test "neovim fails when the release tarball downloads empty" {
    export CURL_STUB_MODE=empty
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/neovim.sh"
    assert_failure
    assert_output --partial 'WARNING: neovim download failed'
}

@test "nvm exits 0 when ~/.nvm already exists" {
    mkdir -p "$HOME/.nvm"
    run_leaf '' "$REAL_SCRIPTS_DIR/install/dev/nvm.sh"
    assert_success
    refute_stub_call '^curl '
}

@test "nvm downloads the pinned installer and runs it" {
    printf 'printf nvm-ok > "$HOME/.nvm-marker"\n' >"$SANDBOX/nvm-fake-install.sh"
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/nvm-fake-install.sh"
    run_leaf '' "$REAL_SCRIPTS_DIR/install/dev/nvm.sh"
    assert_success
    assert_stub_call 'curl .*https://raw\.githubusercontent\.com/nvm-sh/nvm/v0\.39\.0/install\.sh'
    assert_file_exists "$HOME/.nvm-marker"
}

@test "nvm fails when the installer download fails" {
    export CURL_STUB_MODE=fail
    run_leaf '' "$REAL_SCRIPTS_DIR/install/dev/nvm.sh"
    assert_failure
    assert_output --partial 'WARNING: nvm installer download failed'
}

@test "nvm fails loudly when the installer script itself fails" {
    printf 'exit 7\n' >"$SANDBOX/nvm-fake-install.sh"
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/nvm-fake-install.sh"
    run_leaf '' "$REAL_SCRIPTS_DIR/install/dev/nvm.sh"
    assert_failure
    assert_output --partial 'WARNING: nvm installer failed'
}

# Mirror proton-drive-cli.sh's uname -m -> official glibc asset name.
proton_drive_arch() {
    case "$(uname -m)" in
    aarch64 | arm64) printf 'linux-arm64' ;;
    *) printf 'linux-x64' ;;
    esac
}

seed_proton_drive_sha512_stub() {
    mkdir -p "$SANDBOX/bin"
    cp "$TESTS_DIR/helpers/proton-drive-sha512sum-stub" "$SANDBOX/bin/sha512sum"
    chmod +x "$SANDBOX/bin/sha512sum"
}

@test "proton-drive-cli refuses to run without TEMP_DIR" {
    mkdir -p "$SANDBOX/dest"
    run env -u TEMP_DIR PATH="$LEAF_PATH" \
        PROTON_DRIVE_INSTALL_DIR="$SANDBOX/dest" \
        bash "$REAL_SCRIPTS_DIR/install/apps/proton-drive-cli.sh"
    assert_failure
    assert_output --partial 'TEMP_DIR is not set'
}

@test "proton-drive-cli exits 0 when the dest already matches the pin" {
    mkdir -p "$SANDBOX/dest"
    printf 'already-installed\n' >"$SANDBOX/dest/proton-drive"
    chmod +x "$SANDBOX/dest/proton-drive"
    seed_proton_drive_sha512_stub
    export PROTON_DRIVE_INSTALL_DIR="$SANDBOX/dest"
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/proton-drive-cli.sh"
    assert_success
    assert_output --partial "already installed"
    assert_output --partial "Sign in later with: proton-drive auth login"
    refute_stub_call '^curl '
    refute_stub_call 'proton-drive auth login'
}

@test "proton-drive-cli downloads, verifies SHA-512, and installs the official binary" {
    mkdir -p "$SANDBOX/dest"
    printf '#!/bin/sh\necho stub-proton-drive\n' >"$SANDBOX/proton-drive-payload"
    chmod +x "$SANDBOX/proton-drive-payload"
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/proton-drive-payload"
    export PROTON_DRIVE_INSTALL_DIR="$SANDBOX/dest"
    seed_proton_drive_sha512_stub
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/proton-drive-cli.sh"
    assert_success
    assert_file_exists "$SANDBOX/dest/proton-drive"
    if [[ ! -x "$SANDBOX/dest/proton-drive" ]]; then
        fail "proton-drive is not executable"
    fi
    assert_output --partial "Installed Proton Drive CLI 0.9.0"
    assert_output --partial "Sign in later with: proton-drive auth login"
    assert_stub_call "curl .*https://proton.me/download/drive/cli/0.9.0/$(proton_drive_arch)/proton-drive"
    refute_stub_call 'musl'
    assert_stub_call '^sudo install -m 755 '
    refute_stub_call 'proton-drive auth login'
    run cat "$STUB_CALL_LOG"
    refute_line --regexp 'auth login'
}

@test "proton-drive-cli fails when the download fails" {
    mkdir -p "$SANDBOX/dest"
    export CURL_STUB_MODE=fail
    export PROTON_DRIVE_INSTALL_DIR="$SANDBOX/dest"
    seed_proton_drive_sha512_stub
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/proton-drive-cli.sh"
    assert_failure
    assert_output --partial 'WARNING: proton-drive download failed'
    assert_file_not_exists "$SANDBOX/dest/proton-drive"
}

@test "proton-drive-cli fails when the download is empty" {
    mkdir -p "$SANDBOX/dest"
    export CURL_STUB_MODE=empty
    export PROTON_DRIVE_INSTALL_DIR="$SANDBOX/dest"
    seed_proton_drive_sha512_stub
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/proton-drive-cli.sh"
    assert_failure
    assert_output --partial 'WARNING: proton-drive download failed'
    assert_file_not_exists "$SANDBOX/dest/proton-drive"
    assert_file_not_exists "$TEMP_DIR/proton-drive"
}

@test "proton-drive-cli fails on a SHA-512 mismatch" {
    mkdir -p "$SANDBOX/dest" "$SANDBOX/bin"
    printf 'not-the-official-binary\n' >"$SANDBOX/proton-drive-payload"
    ln -s "$(command -v sha512sum)" "$SANDBOX/bin/sha512sum"
    ln -s "$(command -v awk)" "$SANDBOX/bin/awk"
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/proton-drive-payload"
    export PROTON_DRIVE_INSTALL_DIR="$SANDBOX/dest"
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/proton-drive-cli.sh"
    assert_failure
    assert_output --partial 'SHA-512 mismatch'
    assert_file_not_exists "$SANDBOX/dest/proton-drive"
    assert_file_not_exists "$TEMP_DIR/proton-drive"
}

@test "proton-drive-cli fails when no SHA-512 tool is available" {
    mkdir -p "$SANDBOX/dest"
    printf '#!/bin/sh\n' >"$SANDBOX/proton-drive-payload"
    export CURL_STUB_MODE=copy CURL_STUB_SOURCE="$SANDBOX/proton-drive-payload"
    export PROTON_DRIVE_INSTALL_DIR="$SANDBOX/dest"
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/proton-drive-cli.sh"
    assert_failure
    assert_output --partial 'neither sha512sum nor shasum is available'
    assert_file_not_exists "$SANDBOX/dest/proton-drive"
    assert_file_not_exists "$TEMP_DIR/proton-drive"
}

# OpenCode Desktop resolves its .deb from the opencode.ai update channel JSON
# and verifies the download against the channel sha256 before installing.
seed_channel_tools() {
    mkdir -p "$SANDBOX/bin"
    local tool
    for tool in grep sed head sha256sum; do
        ln -sf "$(command -v "$tool")" "$SANDBOX/bin/$tool"
    done
}

# Write a channel JSON advertising $1's real sha256 (so the deb download that
# returns $1 passes verification) and the $2 version's official URL shape.
make_channel_json() {
    local deb_path="$1"
    local json_path="$2"
    local version="${3:-9.9.9}"
    # No trailing newline: CURL_STUB_BODY_FILE is round-tripped through
    # command substitution, which strips trailing newlines.
    printf 'fake-opencode-desktop-deb' >"$deb_path"
    local checksum
    checksum="$(sha256sum "$deb_path" | cut -d ' ' -f 1)"
    printf '{"metadata":{"version":"%s","targets":{"linux-x64-deb":{"url":"https://opencode.ai/files/bin/%s/opencode-desktop-linux-amd64.deb","sha256":"%s"}}},"history":[]}' \
        "$version" "$version" "$checksum" >"$json_path"
}

@test "opencode-desktop exits 0 when the opencode package is already installed" {
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/opencode-desktop.sh"
    assert_success
    refute_stub_call '^curl '
    refute_stub_call '^apt-get '
}

@test "opencode-desktop refuses to run without TEMP_DIR" {
    export DPKG_STUB_MISSING=opencode
    run env -u TEMP_DIR PATH="$LEAF_PATH" \
        SUDO_SANDBOX_ROOT="$FAKE_ROOT" \
        bash "$REAL_SCRIPTS_DIR/install/apps/opencode-desktop.sh"
    assert_failure
    assert_output --partial 'TEMP_DIR is not set'
}

@test "opencode-desktop resolves the channel, verifies sha256, and installs the deb" {
    export DPKG_STUB_MISSING=opencode
    seed_channel_tools
    make_channel_json "$SANDBOX/opencode-desktop.deb" "$SANDBOX/channel.json"
    export CURL_STUB_MODE=dual
    CURL_STUB_BODY="$(cat "$SANDBOX/channel.json")"
    export CURL_STUB_BODY
    CURL_STUB_BODY_FILE="$(cat "$SANDBOX/opencode-desktop.deb")"
    export CURL_STUB_BODY_FILE
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/opencode-desktop.sh"
    assert_success
    assert_stub_call 'curl .*https://opencode\.ai/update/api/latest/desktop/opencode/'
    assert_stub_call 'curl .*https://opencode\.ai/files/bin/9\.9\.9/opencode-desktop-linux-amd64\.deb'
    assert_stub_call '^sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends .*opencode-desktop\.deb$'
    assert_stub_call '^sudo DEBIAN_FRONTEND=noninteractive apt-get install -f -y --no-install-recommends$'
}

@test "opencode-desktop fails when the channel JSON download fails" {
    export DPKG_STUB_MISSING=opencode
    export CURL_STUB_MODE=fail
    run_leaf '' "$REAL_SCRIPTS_DIR/install/apps/opencode-desktop.sh"
    assert_failure
    assert_output --partial 'WARNING: opencode-desktop channel download failed'
    refute_stub_call '^apt-get '
}

@test "opencode-desktop fails when the channel has no linux-x64-deb target" {
    export DPKG_STUB_MISSING=opencode
    seed_channel_tools
    export CURL_STUB_MODE=dual
    export CURL_STUB_BODY='{"metadata":{"targets":{}}}'
    export CURL_STUB_BODY_FILE='ignored'
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/opencode-desktop.sh"
    assert_failure
    assert_output --partial 'could not resolve the opencode-desktop linux-x64-deb target'
    refute_stub_call '^apt-get '
}

@test "opencode-desktop fails on a sha256 mismatch" {
    export DPKG_STUB_MISSING=opencode
    seed_channel_tools
    export CURL_STUB_MODE=dual
    export CURL_STUB_BODY='{"metadata":{"targets":{"linux-x64-deb":{"url":"https://opencode.ai/files/bin/9.9.9/opencode-desktop-linux-amd64.deb","sha256":"0000000000000000000000000000000000000000000000000000000000000000"}}}}'
    export CURL_STUB_BODY_FILE='not-the-official-deb'
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/opencode-desktop.sh"
    assert_failure
    assert_output --partial 'sha256 mismatch'
    assert_file_not_exists "$TEMP_DIR/opencode-desktop.deb"
    refute_stub_call '^apt-get '
}

@test "opencode-desktop fails when the deb download is empty" {
    export DPKG_STUB_MISSING=opencode
    seed_channel_tools
    export CURL_STUB_MODE=dual
    export CURL_STUB_BODY='{"metadata":{"targets":{"linux-x64-deb":{"url":"https://opencode.ai/files/bin/9.9.9/opencode-desktop-linux-amd64.deb","sha256":"5255e3f090484b53c2ac7ac66acc3c8ae7ebd0542ef6d210e433cf9b75820e40"}}}}'
    export CURL_STUB_BODY_FILE=''
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/opencode-desktop.sh"
    assert_failure
    assert_output --partial 'WARNING: opencode-desktop download is empty'
    assert_file_not_exists "$TEMP_DIR/opencode-desktop.deb"
    refute_stub_call '^apt-get '
}

@test "opencode-desktop fails when the deb download fails" {
    export DPKG_STUB_MISSING=opencode
    seed_channel_tools
    export CURL_STUB_MODE=dual
    export CURL_STUB_BODY='{"metadata":{"targets":{"linux-x64-deb":{"url":"https://opencode.ai/files/bin/9.9.9/opencode-desktop-linux-amd64.deb","sha256":"5255e3f090484b53c2ac7ac66acc3c8ae7ebd0542ef6d210e433cf9b75820e40"}}}}'
    export CURL_STUB_BODY_FILE=''
    export CURL_STUB_FILE_FAIL=1
    run_leaf "$SANDBOX/bin" "$REAL_SCRIPTS_DIR/install/apps/opencode-desktop.sh"
    assert_failure
    assert_output --partial 'WARNING: opencode-desktop download failed'
    assert_file_not_exists "$TEMP_DIR/opencode-desktop.deb"
    refute_stub_call '^apt-get '
}
