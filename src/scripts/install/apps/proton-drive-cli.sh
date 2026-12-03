#!/bin/bash
# Official Proton Drive CLI binary (not the Proton Drive desktop app, and
# not rclone's protondrive backend).
# Official pins from https://proton.me/download/drive/cli/index.html
# (current: 0.9.0, 2026-10-05). Bump PROTON_DRIVE_CLI_VERSION and both
# SHA-512 sums together when a new release is published.
# A failed download or checksum mismatch exits non-zero so orchestrators
# surface the failure. Sign-in is left to the user; this script never
# runs `proton-drive auth login`.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/download.sh
source "$DIR/../../lib/download.sh"

PROTON_DRIVE_CLI_VERSION="0.9.0"
PROTON_DRIVE_CLI_SHA512_LINUX_ARM64="c8d5a6b174e57f06d05cb5483400b9963faf58e743b6b33706bb73ecff718047ffce6b439994255b94b5b226b90d2e91bef7418ec96c1c3f5d8bf39b6cd01321"
PROTON_DRIVE_CLI_SHA512_LINUX_X64="3533025ba69ae112b64e3e01fbcc1ad0688136a4043f6cf6a72886967d85fdcd9ec235479c2e113171614be5225bfba93427509a05ca5aa6071d924fa7e91ca8"

# SHA-512 of a file as a bare hex digest. Linux provides sha512sum; macOS
# and some test hosts provide shasum as a fallback.
file_sha512() {
    local file="$1"
    local digest

    if command -v sha512sum >/dev/null 2>&1; then
        digest="$(sha512sum "$file")" || return 1
        printf '%s\n' "${digest%% *}"
    elif command -v shasum >/dev/null 2>&1; then
        digest="$(shasum -a 512 "$file")" || return 1
        printf '%s\n' "${digest%% *}"
    else
        return 1
    fi
}

if [[ -z "${TEMP_DIR:-}" ]]; then
    echo 'ERROR: TEMP_DIR is not set; run via an orchestrator' >&2
    exit 1
fi

arch=""
checksum=""
case "$(uname -m)" in
aarch64 | arm64)
    arch="linux-arm64"
    checksum="$PROTON_DRIVE_CLI_SHA512_LINUX_ARM64"
    ;;
x86_64 | amd64)
    arch="linux-x64"
    checksum="$PROTON_DRIVE_CLI_SHA512_LINUX_X64"
    ;;
*)
    echo "ERROR: unsupported architecture for Proton Drive CLI: $(uname -m)" >&2
    exit 1
    ;;
esac

dest_dir="${PROTON_DRIVE_INSTALL_DIR:-/usr/local/bin}"
dest="$dest_dir/proton-drive"

if [[ -x "$dest" ]]; then
    actual="$(file_sha512 "$dest" || true)"
    if [[ -n "$actual" && "$actual" == "$checksum" ]]; then
        echo "Proton Drive CLI ${PROTON_DRIVE_CLI_VERSION} already installed at $dest"
        echo "Sign in later with: proton-drive auth login"
        exit 0
    fi
fi

url="https://proton.me/download/drive/cli/${PROTON_DRIVE_CLI_VERSION}/${arch}/proton-drive"
proton_drive_cli="$TEMP_DIR/proton-drive"
if ! download_installer "$url" "$proton_drive_cli"; then
    echo 'WARNING: proton-drive download failed' >&2
    exit 1
fi

actual="$(file_sha512 "$proton_drive_cli" || true)"
if [[ -z "$actual" ]]; then
    echo 'ERROR: neither sha512sum nor shasum is available to verify Proton Drive CLI' >&2
    rm -f "$proton_drive_cli"
    exit 1
fi
if [[ "$actual" != "$checksum" ]]; then
    echo "ERROR: SHA-512 mismatch for Proton Drive CLI ${PROTON_DRIVE_CLI_VERSION} ($arch)" >&2
    rm -f "$proton_drive_cli"
    exit 1
fi

chmod +x "$proton_drive_cli"
sudo install -m 755 "$proton_drive_cli" "$dest"
rm -f "$proton_drive_cli"

echo "Installed Proton Drive CLI ${PROTON_DRIVE_CLI_VERSION} to $dest"
echo "Sign in later with: proton-drive auth login"
