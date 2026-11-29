#!/bin/bash
# Standard Notes AppImage from the official GitHub release into ~/AppImages.
# The AppImage needs FUSE2 (libfuse2t64, installed via base.packages).

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/download.sh
source "$DIR/../../lib/download.sh"

mkdir -p "$HOME/AppImages"
if compgen -G "$HOME/AppImages/standard-notes-*-linux-x86_64.AppImage" >/dev/null; then
    exit 0
fi

# Tag looks like @standardnotes/desktop@3.203.0; the AppImage is published
# as standard-notes-<version>-linux-x86_64.AppImage.
standard_notes_tag=$(github_latest_release_tag standardnotes/app) || exit 1
standard_notes_version=${standard_notes_tag##*@}
standard_notes_appimage="$HOME/AppImages/standard-notes-${standard_notes_version}-linux-x86_64.AppImage"

if ! download_installer \
    "https://github.com/standardnotes/app/releases/latest/download/standard-notes-${standard_notes_version}-linux-x86_64.AppImage" \
    "$standard_notes_appimage"; then
    echo 'ERROR: Standard Notes AppImage download failed' >&2
    exit 1
fi
chmod +x "$standard_notes_appimage"
