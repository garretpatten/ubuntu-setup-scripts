#!/bin/bash
# OpenCode Desktop (GUI client) from the official .deb build. The version is
# resolved from the update channel JSON (https://opencode.ai/desktop), so no
# release is pinned here, and the download is verified against the channel's
# sha256 before it is installed.

# The deb package is named `opencode` and ships /usr/bin/opencode. The CLI
# installed by install/dev/opencode.sh lives at ~/.opencode/bin/opencode
# without dpkg state, so the guard must be dpkg, not `command -v opencode`.
if dpkg -s opencode >/dev/null 2>&1; then
    exit 0
fi

if [[ -z "${TEMP_DIR:-}" ]]; then
    echo 'ERROR: TEMP_DIR is not set; run via an orchestrator' >&2
    exit 1
fi

desktop_deb="$TEMP_DIR/opencode-desktop.deb"
channel_url="https://opencode.ai/update/api/latest/desktop/opencode/"

channel=$(curl -fsSL --connect-timeout 30 --retry 3 --retry-delay 2 "$channel_url" 2>/dev/null) || {
    echo 'WARNING: opencode-desktop channel download failed' >&2
    exit 1
}

# The channel's current-version targets map precedes its release history, so
# the first linux-x64-deb match is the version the channel advertises.
target=$(printf '%s' "$channel" | grep -oE '"linux-x64-deb":\{"url":"[^"]+","sha256":"[a-f0-9]{64}"' | head -1)
deb_url=$(printf '%s' "$target" | sed -n 's/.*"url":"\([^"]*\)".*/\1/p')
deb_sha256=$(printf '%s' "$target" | sed -n 's/.*"sha256":"\([a-f0-9]\{64\}\)".*/\1/p')
if [[ -z "$deb_url" || -z "$deb_sha256" ]]; then
    echo 'ERROR: could not resolve the opencode-desktop linux-x64-deb target' >&2
    exit 1
fi

if ! curl -fsSL --connect-timeout 30 --max-time 600 --retry 3 --retry-delay 2 \
    "$deb_url" -o "$desktop_deb"; then
    echo 'WARNING: opencode-desktop download failed' >&2
    rm -f "$desktop_deb"
    exit 1
fi
if [[ ! -s "$desktop_deb" ]]; then
    echo 'WARNING: opencode-desktop download is empty' >&2
    rm -f "$desktop_deb"
    exit 1
fi

if ! printf '%s  %s\n' "$deb_sha256" "$desktop_deb" | sha256sum -c --status >/dev/null 2>&1; then
    echo "ERROR: sha256 mismatch for $desktop_deb (expected $deb_sha256)" >&2
    rm -f "$desktop_deb"
    exit 1
fi

sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$desktop_deb" || exit 1
sudo DEBIAN_FRONTEND=noninteractive apt-get install -f -y --no-install-recommends || true
