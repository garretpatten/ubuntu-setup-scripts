#!/bin/bash

add_repo_keyring_from_curl() {
    local key_url="$1"
    local keyring_path="$2"

    if [[ ! -f "$keyring_path" ]]; then
        curl -fsSL "$key_url" | sudo gpg --dearmor -o "$keyring_path" || true
    fi
}

add_repo_keyring_from_wget() {
    local key_url="$1"
    local keyring_path="$2"
    local key_file

    key_file="$TEMP_DIR/repo-key-$(basename "$keyring_path").asc"

    if [[ ! -f "$keyring_path" ]]; then
        wget -qO "$key_file" "$key_url" || true
        if [[ -f "$key_file" ]]; then
            gpg --dearmor <"$key_file" | sudo tee "$keyring_path" >/dev/null || true
        fi
    fi
}

add_repo_list_if_missing() {
    local list_path="$1"
    local grep_pattern="$2"
    local deb_line="$3"

    if [[ ! -f "$list_path" ]] || ! grep -q "$grep_pattern" "$list_path" 2>/dev/null; then
        echo "$deb_line" | sudo tee "$list_path" >/dev/null || true
    fi
}

expand_repo_deb_line() {
    local deb_line="$1"
    deb_line="${deb_line//ARCH/$(dpkg --print-architecture)}"
    deb_line="${deb_line//CODENAME/$(lsb_release -cs)}"
    printf '%s' "$deb_line"
}

setup_bruno_repo() {
    if command -v bruno >/dev/null 2>&1; then
        return 0
    fi

    # Tests override APT_KEYRINGS_DIR so the [[ -f ]] check stays in the
    # sandbox; production defaults to the real apt keyrings directory.
    local keyrings_dir="${APT_KEYRINGS_DIR:-/etc/apt/keyrings}"
    local bruno_keyring="$keyrings_dir/bruno.gpg"
    if [[ ! -f "$bruno_keyring" ]]; then
        curl -fsSL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x9FA6017ECABE0266" |
            sudo gpg --dearmor -o "$bruno_keyring" || true
        sudo chmod 644 "$bruno_keyring" 2>/dev/null || true
    fi

    add_repo_list_if_missing \
        "/etc/apt/sources.list.d/bruno.list" \
        debian.usebruno.com \
        "deb [arch=amd64 signed-by=$bruno_keyring] http://debian.usebruno.com/ bruno stable"
}

setup_nodesource_repo() {
    local keyrings_dir="${APT_KEYRINGS_DIR:-/etc/apt/keyrings}"
    local nodesource_key="$keyrings_dir/nodesource.gpg"
    local nodesource_list="/etc/apt/sources.list.d/nodesource.list"

    sudo mkdir -p "$keyrings_dir"
    add_repo_keyring_from_curl \
        "https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key" \
        "$nodesource_key"
    add_repo_list_if_missing \
        "$nodesource_list" \
        "deb.nodesource.com/node_24.x" \
        "deb [signed-by=${nodesource_key}] https://deb.nodesource.com/node_24.x nodistro main"
}

setup_tailscale_repo() {
    # Official Tailscale keys are already-dearmored *.noarmor.gpg files;
    # write them as-is and do not pipe through gpg --dearmor. The key and
    # list URLs are Ubuntu-codename-specific (noble, resolute, ...).
    # Tests override TAILSCALE_KEYRINGS_DIR / TAILSCALE_LIST_PATH so the
    # writes stay in the sandbox; production uses the official paths.
    local codename keyrings_dir keyring list_path key_tmp list_tmp

    codename="$(lsb_release -cs 2>/dev/null || true)"
    if [[ -z "$codename" ]]; then
        echo "WARNING: could not detect Ubuntu codename; skipping Tailscale repo" >&2
        return 0
    fi

    keyrings_dir="${TAILSCALE_KEYRINGS_DIR:-/usr/share/keyrings}"
    keyring="$keyrings_dir/tailscale-archive-keyring.gpg"
    list_path="${TAILSCALE_LIST_PATH:-/etc/apt/sources.list.d/tailscale.list}"

    sudo mkdir -p --mode=0755 "$keyrings_dir"

    if [[ ! -f "$keyring" ]]; then
        key_tmp="$(mktemp)"
        if curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/${codename}.noarmor.gpg" -o "$key_tmp" && [[ -s "$key_tmp" ]]; then
            sudo install -m 644 "$key_tmp" "$keyring" || true
        fi
        rm -f "$key_tmp"
    fi

    if [[ ! -f "$list_path" ]] || ! grep -q "pkgs.tailscale.com" "$list_path" 2>/dev/null; then
        list_tmp="$(mktemp)"
        if curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/${codename}.tailscale-keyring.list" -o "$list_tmp" && [[ -s "$list_tmp" ]]; then
            sudo install -m 644 "$list_tmp" "$list_path" || true
        fi
        rm -f "$list_tmp"
    fi
}

setup_repo_from_manifest_line() {
    local kind="$1"
    shift

    case "$kind" in
    repo)
        local key_url="$1"
        local keyring_path="$2"
        local list_path="$3"
        local grep_pattern="$4"
        local deb_line
        deb_line="$(expand_repo_deb_line "$5")"
        add_repo_keyring_from_curl "$key_url" "$keyring_path"
        add_repo_list_if_missing "$list_path" "$grep_pattern" "$deb_line"
        ;;
    wget)
        local key_url="$1"
        local keyring_path="$2"
        local list_path="$3"
        local grep_pattern="$4"
        local deb_line="$5"
        add_repo_keyring_from_wget "$key_url" "$keyring_path"
        add_repo_list_if_missing "$list_path" "$grep_pattern" "$deb_line"
        ;;
    bruno)
        setup_bruno_repo
        ;;
    nodesource)
        setup_nodesource_repo
        ;;
    tailscale)
        setup_tailscale_repo
        ;;
    esac
}
