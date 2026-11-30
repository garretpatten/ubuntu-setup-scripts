#!/bin/bash
# GDM greeter wallpaper: rebuild the active greeter theme gresource so the
# login screen shows the user's wallpaper instead of the stock gray
# #222222 background.
#
# The greeter background comes from the theme gresource selected by
# update-alternatives (gdm-theme.gresource), not from user gsettings: the
# greeter's gnome-shell instance cannot read files under $HOME, so the
# wallpaper is snapshotted to a world-readable system path and embedded
# into a rebuilt copy of the active theme, registered at priority 20
# (Yaru is 15, the stock theme 10) with #lockDialogGroup repainted to
# the embedded wallpaper.
#
# GNOME upgrades: a major upgrade can reshape the Yaru theme. The build
# records the sha256 of both the wallpaper and the active theme gresource,
# so re-running run-config.sh after an upgrade rebuilds automatically from
# the then-current alternative.
#
# Rollback:
#   sudo update-alternatives --remove gdm-theme.gresource \
#     /usr/local/share/gnome-shell/theme/Custom/gnome-shell-theme.gresource
# restores the Yaru greeter. The patched rule affects the greeter only;
# the in-session lock screen keeps using the user's own wallpaper (the
# user-session shell loads gnome-shell-theme.gresource, not this file).

[[ "$OSTYPE" == linux-gnu* ]] || exit 0

# System paths; tests override these three so the whole build runs inside
# a sandbox (the same pattern as GNOME_BUS_SOCKET in gnome-gsettings.sh).
gdm_theme_gresource="${GDM_THEME_GRESOURCE:-/usr/share/gnome-shell/gdm-theme.gresource}"
wallpaper_snapshot="${GDM_WALLPAPER_SNAPSHOT:-/usr/local/share/backgrounds/garret-wallpaper.png}"
custom_theme_dir="${GDM_CUSTOM_THEME_DIR:-/usr/local/share/gnome-shell/theme/Custom}"
built_gresource="$custom_theme_dir/gnome-shell-theme.gresource"
state_file="$custom_theme_dir/gdm-wallpaper-state"

# Server/CLI installs have no greeter theme; skip cleanly.
[[ -f "$gdm_theme_gresource" ]] || exit 0

# Locate the active theme; the alternative target may differ across
# releases, so never hardcode the Yaru path.
active_theme="$(readlink -f "$gdm_theme_gresource")"
[[ -n "$active_theme" ]] || exit 0

# Resolve the source wallpaper: an explicit override wins, else the
# session wallpaper pinned by gnome-gsettings.sh (picture-uri).
if [[ -n "${GDM_WALLPAPER_SOURCE:-}" ]]; then
    wallpaper_src="$GDM_WALLPAPER_SOURCE"
else
    # shellcheck source=../../lib/gnome-session.sh
    source "$(dirname "$0")/../../lib/gnome-session.sh"
    gnome_session_active || exit 0
    command -v gsettings >/dev/null 2>&1 || exit 0
    # Tests override GNOME_BUS_SOCKET so this gate stays inside the
    # sandbox; production defaults to the real per-user session bus.
    bus_socket="${GNOME_BUS_SOCKET:-/run/user/$(id -u)/bus}"
    [[ -S "$bus_socket" ]] || exit 0
    picture_uri="$(gsettings get org.gnome.desktop.background picture-uri 2>/dev/null)"
    picture_uri="${picture_uri#\'}"
    picture_uri="${picture_uri%\'}"
    wallpaper_src="${picture_uri#file://}"
fi

# No resolvable wallpaper (CLI-only installs, GNOME absent): skip.
[[ -n "$wallpaper_src" && -f "$wallpaper_src" ]] || exit 0

command -v glib-compile-resources >/dev/null 2>&1 || {
    echo 'SKIP: glib-compile-resources not installed (libglib2.0-dev-bin)' >&2
    exit 0
}
command -v gresource >/dev/null 2>&1 || {
    echo 'SKIP: gresource not installed' >&2
    exit 0
}
if [[ -z "${TEMP_DIR:-}" ]]; then
    echo 'ERROR: TEMP_DIR is not set; run via an orchestrator' >&2
    exit 1
fi

wallpaper_hash="$(sha256sum "$wallpaper_src" | awk '{print $1}')"
theme_hash="$(sha256sum "$active_theme" | awk '{print $1}')"

# Idempotence guard: skip the extraction/compile when the built gresource
# already reflects this wallpaper and the current active theme.
if [[ -f "$built_gresource" && -f "$state_file" ]] &&
    grep -qx "wallpaper $wallpaper_hash" "$state_file" 2>/dev/null &&
    grep -qx "theme $theme_hash" "$state_file" 2>/dev/null; then
    echo 'SKIP: gdm theme already built from this wallpaper' >&2
    exit 0
fi

build_dir="$(mktemp -d "$TEMP_DIR/gdm-theme.XXXXXX")"
sourcedir="$build_dir/sourcedir"
manifest="$build_dir/gnome-shell-theme.gresource.xml"
mkdir -p "$sourcedir"

# Snapshot the wallpaper to a world-readable system path: the greeter runs
# as the gdm user and cannot read the file under $HOME.
sudo install -d -m 755 "$(dirname "$wallpaper_snapshot")" ||
    echo 'WARN: could not create the wallpaper snapshot directory' >&2
sudo install -m 644 "$wallpaper_src" "$wallpaper_snapshot" ||
    echo 'WARN: could not snapshot the wallpaper' >&2

# Extract every resource of the active theme into a sourcedir tree keyed
# by the resource path below /org/gnome/shell/theme/, and reconstruct the
# gresource manifest from the same paths.
theme_resources="$(gresource list "$active_theme")" || {
    echo 'WARNING: gresource list failed' >&2
    exit 1
}

{
    printf '<?xml version="1.0" encoding="UTF-8"?>\n'
    printf '<gresources>\n'
    printf '  <gresource prefix="/org/gnome/shell/theme">\n'
    while read -r resource; do
        [[ -n "$resource" ]] || continue
        rel="${resource#/org/gnome/shell/theme/}"
        if [[ "$rel" == "$resource" ]]; then
            echo "WARN: skipping resource outside the theme prefix: $resource" >&2
            continue
        fi
        mkdir -p "$sourcedir/$(dirname "$rel")"
        if ! gresource extract "$active_theme" "$resource" >"$sourcedir/$rel"; then
            echo "WARNING: gresource extract failed for $resource" >&2
            exit 1
        fi
        printf '    <file>%s</file>\n' "$rel"
    done <<<"$theme_resources"
    printf '    <file>wallpaper.png</file>\n'
    printf '  </gresource>\n'
    printf '</gresources>\n'
} >"$manifest"

cp "$wallpaper_src" "$sourcedir/wallpaper.png"

# Repaint every greeter CSS rule that draws the stock gray background so
# it draws the embedded wallpaper instead (light, dark, high-contrast).
patched=0
while IFS= read -r -d '' css; do
    grep -q '#lockDialogGroup' "$css" || continue
    awk '
        {
            if (skip) {
                if ($0 ~ /}/) skip = 0
                next
            }
            if (!replaced && $0 ~ /#lockDialogGroup/) {
                print "#lockDialogGroup {"
                print "  background: url(resource:///org/gnome/shell/theme/wallpaper.png);"
                print "  background-size: cover;"
                print "  background-repeat: no-repeat;"
                print "  background-color: #222222; }"
                replaced = 1
                if ($0 !~ /}/) skip = 1
                next
            }
            print
        }
    ' "$css" >"${css}.patched" &&
        mv "${css}.patched" "$css"
    patched=$((patched + 1))
done < <(find "$sourcedir" -type f -name '*.css' -print0)

if [[ "$patched" -eq 0 ]]; then
    echo 'WARNING: no greeter CSS defines #lockDialogGroup; wallpaper not applied' >&2
    exit 1
fi

if ! glib-compile-resources --sourcedir="$sourcedir" \
    --target="$build_dir/gnome-shell-theme.gresource" "$manifest"; then
    echo 'WARNING: glib-compile-resources failed' >&2
    exit 1
fi

# Install the rebuilt theme and register it at priority 20; --auto then
# selects it over Yaru (15) and the stock theme (10). No dpkg-owned file
# is modified.
sudo install -d -m 755 "$custom_theme_dir" ||
    echo 'WARN: could not create the custom theme directory' >&2
if ! sudo install -m 644 "$build_dir/gnome-shell-theme.gresource" "$built_gresource"; then
    echo 'WARNING: could not install the built gresource' >&2
    exit 1
fi
if ! sudo update-alternatives --install "$gdm_theme_gresource" gdm-theme.gresource \
    "$built_gresource" 20; then
    echo 'WARNING: update-alternatives --install failed' >&2
    exit 1
fi
sudo update-alternatives --auto gdm-theme.gresource ||
    echo 'WARN: update-alternatives --auto failed' >&2

# Record the build inputs so unchanged re-runs skip the extraction/compile.
printf 'wallpaper %s\ntheme %s\n' "$wallpaper_hash" "$theme_hash" >"$build_dir/gdm-wallpaper-state"
sudo install -m 644 "$build_dir/gdm-wallpaper-state" "$state_file" ||
    echo 'WARN: could not record the build state' >&2
