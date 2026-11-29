#!/bin/bash
# Grok Bot desktop agent from its vendor apt repo (downloads.cursor.com).
# grok-bot rewrites its own apt source list on install/upgrade, so its repo
# is intentionally NOT added to install/repos/manifest.

if dpkg -s grok-bot >/dev/null 2>&1; then
    exit 0
fi

packages_index="$TEMP_DIR/grok-bot-Packages"
if ! curl -fsSL --retry 3 --retry-delay 2 \
    "https://downloads.cursor.com/aptrepo/dists/grok-bot/main/binary-amd64/Packages" \
    -o "$packages_index"; then
    echo 'WARNING: grok-bot Packages index unavailable' >&2
    exit 0
fi

# The first Packages stanza is the newest published build.
deb_ref=$(awk '/^Version:/{version=$2} /^Filename:/{print version, $2; exit}' "$packages_index")
grok_bot_version=${deb_ref%% *}
grok_bot_filename=${deb_ref#* }
if [[ -z "$grok_bot_filename" ]]; then
    echo 'WARNING: no grok-bot entry in the Packages index' >&2
    exit 0
fi

grok_bot_deb="$TEMP_DIR/grok-bot_${grok_bot_version}_amd64.deb"
if ! curl -fsSL --retry 3 --retry-delay 2 \
    "https://downloads.cursor.com/aptrepo/$grok_bot_filename" \
    -o "$grok_bot_deb"; then
    echo "WARNING: grok-bot ${grok_bot_version} .deb download failed" >&2
    exit 0
fi

# apt-get (not dpkg -i) so the install waits for the dpkg lock like the
# other .deb installers.
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$grok_bot_deb" || true
sudo DEBIAN_FRONTEND=noninteractive apt-get install -f -y --no-install-recommends || true
