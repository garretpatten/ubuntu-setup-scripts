#!/bin/bash

expand_home_path() {
    local path="$1"

    if [[ "${path:0:1}" != "~" ]]; then
        printf '%s' "$path"
        return 0
    fi
    if [[ "$path" == "~" ]]; then
        printf '%s' "$HOME"
    elif [[ "${path:1:1}" == "/" ]]; then
        printf '%s/%s' "$HOME" "${path:2}"
    else
        printf '%s' "$path"
    fi
}

# dotfiles_root = resolve the checkout that $HOME symlinks must point at: a
# proper clone of the dotfiles repository at ~/Projects/dotfiles. A missing
# clone is created from the canonical repository URL. Overrides are for
# tests: DOTFILES_REPO swaps the source, DOTFILES_HOME the destination.
dotfiles_root() {
    local clone="${DOTFILES_HOME:-$HOME/Projects/dotfiles}"
    local repo="${DOTFILES_REPO:-https://github.com/garretpatten/dotfiles.git}"

    if [[ ! -d "$clone" ]]; then
        mkdir -p "$(dirname "$clone")"
        echo "==> Cloning dotfiles into $clone..." >&2
        git clone "$repo" "$clone" >&2 || return 1
    fi
    printf '%s' "$clone"
}

# ensure_dotfiles_clone = make sure the standalone dotfiles clone exists
# before config steps run. Orchestrators call this up front so leaf scripts
# can rely on the clone being present.
ensure_dotfiles_clone() {
    dotfiles_root >/dev/null
}

copy_dotfile_file() {
    local rel_src="$1"
    local dest root src
    dest="$(expand_home_path "$2")"
    root="$(dotfiles_root)" || return 1
    src="$root/$rel_src"

    [[ -f "$dest" ]] && return 0
    mkdir -p "$(dirname "$dest")"
    cp "$src" "$dest"
}

# Symlink <dotfiles clone>/config/<app>/ → ~/.config/<app>/ (replaces dotfiles setup.sh --link-xdg-config).
link_dotfiles_xdg_config_dirs() {
    local root config_dir
    root="$(dotfiles_root)" || return 1
    config_dir="$root/config"
    [[ -d "$config_dir" ]] || return 0

    shopt -s nullglob
    local xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
    mkdir -p "$xdg"

    local dir name src_abs target bak failed=0
    for dir in "$config_dir/"*/; do
        [[ -d "$dir" ]] || continue
        name="$(basename "${dir%/}")"
        src_abs="$(cd "${dir%/}" && pwd)"
        target="${xdg}/${name}"

        if [[ -e "$target" || -L "$target" ]] && [[ ! -L "$target" ]]; then
            bak="${target}.dotfiles-bak-$(date +%Y%m%d%H%M%S)"
            printf '%s exists; moving to %s\n' "$target" "$bak" >&2
            mv "$target" "$bak" || failed=1
        fi

        if [[ "$(readlink "$target" 2>/dev/null)" == "$src_abs" ]]; then
            continue
        fi

        ln -sfn "$src_abs" "$target"
    done
    shopt -u nullglob
    [[ "$failed" -eq 0 ]]
}

# download_dotfile_url URL SHA256 DEST = download a manifest `url` entry into
# DEST (after ~ expansion), verifying its sha256. A matching destination is
# left untouched; a missing or corrupted one is replaced with the pinned
# content so provisioning stays reproducible. Used for assets that live in
# their own repository (wallpapers) instead of being vendored in the
# dotfiles repository.
download_dotfile_url() {
    local url="$1"
    local expected="$2"
    local dest actual tmp
    dest="$(expand_home_path "$3")"

    if [[ -f "$dest" ]]; then
        actual="$(sha256sum "$dest" | awk '{print $1}')"
        if [[ "$actual" == "$expected" ]]; then
            return 0
        fi
        echo "WARN: $dest does not match the pinned checksum; re-downloading" >&2
    fi

    mkdir -p "$(dirname "$dest")"
    tmp="$(mktemp "${TEMP_DIR:-/tmp}/dotfiles-url.XXXXXX")"
    if ! download_file "$url" "$tmp"; then
        rm -f "$tmp"
        echo "ERROR: download of $url failed" >&2
        return 1
    fi
    actual="$(sha256sum "$tmp" | awk '{print $1}')"
    if [[ "$actual" != "$expected" ]]; then
        rm -f "$tmp"
        echo "ERROR: download of $url failed checksum verification" >&2
        return 1
    fi
    mv "$tmp" "$dest"
    chmod 644 "$dest"
}

install_dotfiles_from_manifest() {
    local manifest="$1"
    local line kind arg1 arg2 arg3
    local failed=0

    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ -z "${line// /}" ]] && continue

        read -r kind arg1 arg2 arg3 <<<"$line"
        case "$kind" in
        file)
            copy_dotfile_file "$arg1" "$arg2" || failed=1
            ;;
        url)
            download_dotfile_url "$arg1" "$arg2" "$arg3" || failed=1
            ;;
        esac
    done <"$manifest"

    [[ "$failed" -eq 0 ]]
}
