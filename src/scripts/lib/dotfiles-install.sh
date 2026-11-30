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
# before config steps run, init its pinned submodules (obsidian-skills), and
# record the path in ~/.dotfiles_path for home/.zshrc. Orchestrators call
# this up front so leaf scripts can rely on the clone being present.
ensure_dotfiles_clone() {
    local clone
    clone="$(dotfiles_root)" || return 1
    if ! git -C "$clone" submodule update --init --recursive >/dev/null 2>&1; then
        echo "WARN: could not init dotfiles submodules in $clone" >&2
    fi
    printf '%s\n' "$clone" >"$HOME/.dotfiles_path"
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

# link_dotfile_file REL_SRC DEST = symlink a manifest `link` entry from the
# clone so pulls flow straight through to the machine. An existing non-link
# destination is backed up; an already-correct link is left alone.
link_dotfile_file() {
    local rel_src="$1"
    local dest root src
    dest="$(expand_home_path "$2")"
    root="$(dotfiles_root)" || return 1
    src="$root/$rel_src"

    if [[ -L "$dest" && "$(readlink "$dest")" == "$src" ]]; then
        return 0
    fi
    if [[ -e "$dest" && ! -L "$dest" ]]; then
        mv "$dest" "${dest}.dotfiles-bak-$(date +%Y%m%d%H%M%S)"
    fi
    mkdir -p "$(dirname "$dest")"
    ln -sfn "$src" "$dest"
}

# Whole-dir symlink targets for state-free config dirs. Hybrid apps (runtime
# state or per-OS entry files) are linked separately: opencode via
# link_opencode_hybrid, ghostty via link_ghostty_hybrid.
XDG_LINK_SKIP_DIRS=(ghostty opencode)

# Symlink <dotfiles clone>/config/<app>/ → ~/.config/<app>/ for every app
# except the hybrids (replaces dotfiles setup.sh --link-xdg-config).
link_dotfiles_xdg_config_dirs() {
    local root config_dir
    root="$(dotfiles_root)" || return 1
    config_dir="$root/config"
    [[ -d "$config_dir" ]] || return 0

    shopt -s nullglob
    local xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
    mkdir -p "$xdg"

    local dir name src_abs target bak excluded skip failed=0
    for dir in "$config_dir/"*/; do
        [[ -d "$dir" ]] || continue
        name="$(basename "${dir%/}")"
        skip=0
        for excluded in "${XDG_LINK_SKIP_DIRS[@]}"; do
            if [[ "$name" == "$excluded" ]]; then
                skip=1
                break
            fi
        done
        if [[ "$skip" -eq 1 ]]; then
            continue
        fi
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

# opencode writes runtime state (cli.json updates, package files) into its
# config dir, so the dir stays real and only config entries link into the
# clone. A whole-dir symlink from an earlier layout is removed first.
link_opencode_hybrid() {
    local root xdg name src target failed=0
    root="$(dotfiles_root)" || return 1
    xdg="${XDG_CONFIG_HOME:-$HOME/.config}"

    if [[ -L "$xdg/opencode" ]]; then
        rm "$xdg/opencode"
    fi
    mkdir -p "$xdg/opencode"
    for name in AGENTS.md commands opencode.jsonc skills cli.json; do
        src="$root/config/opencode/$name"
        target="$xdg/opencode/$name"
        if [[ ! -e "$src" ]]; then
            echo "WARN: missing $src; skipping" >&2
            continue
        fi
        if [[ -L "$target" && "$(readlink "$target")" == "$src" ]]; then
            continue
        fi
        if [[ -e "$target" && ! -L "$target" ]]; then
            mv "$target" "${target}.dotfiles-bak-$(date +%Y%m%d%H%M%S)"
        fi
        ln -sfn "$src" "$target" || failed=1
    done
    return "$failed"
}

# ghostty has no conditional includes and the dotfiles clone ships no config
# entry file (base.conf + per-OS variants only), so per-OS selection happens
# here: keep a real dir with a generated entry that config-file-includes
# base.conf plus the OS variant, and a themes symlink for the custom palette.
link_ghostty_hybrid() {
    local root xdg variant src failed=0
    root="$(dotfiles_root)" || return 1
    xdg="${XDG_CONFIG_HOME:-$HOME/.config}"

    case "$(uname -s)" in
    Darwin) variant=macos.conf ;;
    *) variant=linux.conf ;;
    esac

    if [[ -L "$xdg/ghostty" ]]; then
        rm "$xdg/ghostty"
    fi
    mkdir -p "$xdg/ghostty"
    printf 'config-file = %s/config/ghostty/base.conf\nconfig-file = %s/config/ghostty/%s\n' \
        "$root" "$root" "$variant" >"$xdg/ghostty/config" || failed=1

    src="$root/config/ghostty/themes"
    if [[ -L "$xdg/ghostty/themes" && "$(readlink "$xdg/ghostty/themes")" == "$src" ]]; then
        return "$failed"
    fi
    if [[ -e "$xdg/ghostty/themes" && ! -L "$xdg/ghostty/themes" ]]; then
        mv "$xdg/ghostty/themes" "$xdg/ghostty/themes.dotfiles-bak-$(date +%Y%m%d%H%M%S)"
    fi
    ln -sfn "$src" "$xdg/ghostty/themes" || failed=1
    return "$failed"
}

# tmux reads ~/.config/tmux/tmux.conf via the Tier-1 symlink. A ~/.tmux.conf
# shim from an earlier layout would shadow it, so back it up out of the way
# when present.
remove_tmux_shim() {
    local shim="$HOME/.tmux.conf"
    if [[ -f "$shim" && ! -L "$shim" ]]; then
        mv "$shim" "${shim}.dotfiles-bak-$(date +%Y%m%d%H%M%S)"
    fi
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
        link)
            link_dotfile_file "$arg1" "$arg2" || failed=1
            ;;
        url)
            download_dotfile_url "$arg1" "$arg2" "$arg3" || failed=1
            ;;
        esac
    done <"$manifest"

    [[ "$failed" -eq 0 ]]
}
