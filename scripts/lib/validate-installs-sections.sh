#!/usr/bin/env bash
# Shared install validation sections used by validate-installs*.sh.
# Sourced scripts are expected to set PATH and source validate-common.sh first.

validate_preflight() {
    section 'Preflight'
    check_version curl curl --version
    check_version wget wget --version
}

validate_cli_packages() {
    section 'Packages'
    if command -v batcat >/dev/null 2>&1; then
        check_version bat batcat --version
    elif command -v bat >/dev/null 2>&1; then
        check_version bat bat --version
    else
        fail bat 'batcat or bat'
    fi
    check_version eza eza --version
    check_version fd fdfind --version
    check_version git git --version
    check_version htop htop --version
    check_version jq jq --version
    check_version fzf fzf --version
    check_version zoxide zoxide --version
    check_version whois whois --version
    check_version tldr tldr --version
    check_path tldr-cache-en "$HOME/.cache/tealdeer/tldr-pages/pages.en"
    check_version tree-sitter tree-sitter --version
    check_version pkg-config pkg-config --version
    check_dpkg libsecret-1-0 libsecret-1-0
    check_dpkg libsecret-1-dev libsecret-1-dev
    check_version lazygit lazygit --version
    check_version lazydocker lazydocker --version
    check_version ripgrep rg --version
    check_dpkg unzip unzip
    check_version vim vim --version
    check_version yazi yazi --version
    check_version btop btop --version
    check_version fastfetch fastfetch --version
    check_version flatpak flatpak --version
    check_dpkg age age
    check_dpkg libfuse2t64 libfuse2t64
    check_dpkg yamllint yamllint
}

validate_media() {
    section 'Media'
    check_version vlc vlc --version
    check_version ffmpeg ffmpeg -version
}

validate_productivity() {
    section 'Productivity'
    check_version libreoffice libreoffice --version
    check_dpkg keepassxc keepassxc
    check_version flameshot flameshot --version
    check_command redshift redshift
    check_path appimages "$HOME/AppImages"
    if compgen -G "$HOME/AppImages/standard-notes-*-linux-x86_64.AppImage" >/dev/null; then
        pass standard-notes 'AppImage in ~/AppImages'
    else
        fail standard-notes "$HOME/AppImages/standard-notes-*-linux-x86_64.AppImage"
    fi
}

validate_snaps() {
    section 'Snaps'
    if command -v zoom >/dev/null 2>&1; then
        pass zoom "$(version_of zoom --version)"
    elif snap_installed zoom-client; then
        pass zoom 'snap: zoom-client'
    else
        fail zoom 'snap: zoom-client'
    fi

    if command -v zaproxy >/dev/null 2>&1; then
        pass zaproxy "$(command -v zaproxy)"
    elif snap_installed zaproxy; then
        pass zaproxy 'snap: zaproxy'
    else
        fail zaproxy 'snap: zaproxy'
    fi

    if snap_installed obsidian; then
        pass obsidian 'snap: obsidian'
    else
        fail obsidian 'snap: obsidian'
    fi

    if snap_installed steam; then
        pass steam 'snap: steam'
    else
        fail steam 'snap: steam'
    fi
}

validate_deb_apps() {
    section '.deb Apps'
    check_dpkg etcher balena-etcher
    check_dpkg opencode-desktop opencode
}

validate_browsers() {
    section 'Browsers'
    check_version brave brave-browser --version
    check_version google-chrome google-chrome --version
}

validate_nvm() {
    section 'nvm'
    check_path nvm "$HOME/.nvm/nvm.sh"
}

validate_dev() {
    section 'Dev'
    check_version node node --version
    check_version npm npm --version
    check_version python3 python3 --version
    check_version go go version
    check_version ruby ruby --version
    check_version rustc rustc --version
    check_version cargo cargo --version
    check_version php php --version
    check_version composer composer --version
    check_version java java --version
    if command -v julia >/dev/null 2>&1; then
        check_version julia julia --version
    else
        pass julia 'optional (not in apt on all Ubuntu releases)'
    fi
    check_version lua lua5.4 -e 'print(_VERSION)'
    check_version luarocks luarocks --version
    check_version gcc gcc --version
    if command -v gem >/dev/null 2>&1 && gem list solargraph -i >/dev/null 2>&1; then
        pass solargraph-gem 'gem: solargraph'
    else
        fail solargraph-gem 'gem install --user-install solargraph'
    fi
    check_version docker docker --version
    check_version docker-compose docker compose version
    if docker info >/dev/null 2>&1; then
        pass docker-daemon 'docker info'
    else
        fail docker-daemon 'docker info'
    fi
    check_version neovim nvim --version
    check_version gh gh --version
    check_version shellcheck shellcheck --version

    # python3-pynvim is the 26.04 name; python3-neovim is the optional
    # fallback for older Ubuntu releases.
    if python3 -c 'import pynvim' >/dev/null 2>&1; then
        pass python3-pynvim 'python3 -c "import pynvim"'
    elif dpkg -s python3-neovim >/dev/null 2>&1; then
        pass python3-neovim 'optional fallback for older Ubuntu releases'
    else
        fail python3-pynvim 'apt python3-pynvim (or the python3-neovim fallback)'
    fi

    check_dpkg php-curl php-curl

    check_command bash-language-server bash-language-server
    check_command pyright pyright
    check_command typescript-language-server typescript-language-server
    check_command yaml-language-server yaml-language-server
    check_command lua-language-server lua-language-server
    check_path opencode "$HOME/.opencode/bin/opencode"

    if command -v semgrep >/dev/null 2>&1; then
        pass semgrep "$(version_of semgrep --version)"
    else
        fail semgrep 'pipx install semgrep'
    fi

    if command -v vue >/dev/null 2>&1; then
        pass vue-cli "$(version_of vue --version)"
    else
        fail vue-cli 'npm global @vue/cli'
    fi

    if command -v agent >/dev/null 2>&1; then
        pass cursor-agent "$(version_of agent --version)"
    elif command -v cursor-agent >/dev/null 2>&1; then
        pass cursor-agent "$(version_of cursor-agent --version)"
    else
        fail cursor-agent "agent CLI (cursor.com/install -> ${HOME}/.local/bin/agent)"
    fi

    check_version ollama ollama --version
}

validate_dev_desktop() {
    section 'Dev (desktop)'
    check_dpkg bruno bruno
}

validate_security_cli() {
    section 'Security'
    check_version nmap nmap --version
    check_version exiftool exiftool -ver
    check_version openvpn openvpn --version
    check_version tailscale tailscale version
    check_dpkg ufw ufw
    check_path ufw-docker /usr/local/bin/ufw-docker
    check_path hacking-payloads "$HOME/Hacking/PayloadsAllTheThings"
    check_path hacking-seclists "$HOME/Hacking/SecLists"
}

validate_security_desktop() {
    section 'Security (desktop)'
    check_dpkg signal-desktop signal-desktop

    if command -v proton-pass >/dev/null 2>&1; then
        pass proton-pass "$(command -v proton-pass)"
    elif dpkg -s proton-pass >/dev/null 2>&1; then
        pass proton-pass "$(dpkg -s proton-pass 2>/dev/null | awk -F': ' '/^Version:/{print $2; exit}')"
    else
        fail proton-pass 'desktop .deb (proton-pass)'
    fi

    check_dpkg proton-vpn proton-vpn-gnome-desktop
    check_dpkg grok-bot grok-bot
}

validate_pass_cli() {
    section 'pass-cli'
    check_version pass-cli pass-cli --version
}

validate_proton_drive_cli() {
    section 'proton-drive'
    check_version proton-drive proton-drive version
}

validate_shell() {
    section 'Shell'
    check_version zsh zsh --version
    check_version tmux tmux -V
    if command -v oh-my-posh >/dev/null 2>&1; then
        check_version oh-my-posh oh-my-posh --version
    elif [[ -x "${HOME}/.local/bin/oh-my-posh" ]]; then
        pass oh-my-posh "$("${HOME}/.local/bin/oh-my-posh" --version 2>/dev/null | head -n1)"
    else
        fail oh-my-posh 'oh-my-posh (~/.local/bin/oh-my-posh)'
    fi
    check_dpkg zsh-autosuggestions zsh-autosuggestions
    check_dpkg zsh-syntax-highlighting zsh-syntax-highlighting
    check_dpkg fonts-font-awesome fonts-font-awesome
    check_dpkg fonts-firacode fonts-firacode
    check_path meslo-nerd-font /usr/share/fonts/meslo-nerd-font

    if command -v ghostty >/dev/null 2>&1; then
        pass ghostty "$(version_of ghostty --version)"
    else
        fail ghostty 'ghostty terminal'
    fi
}

validate_gnome() {
    section 'GNOME'
    check_dpkg gnome-tweaks gnome-tweaks
    check_dpkg gnome-shell-extensions gnome-shell-extensions
    check_dpkg gnome-shell-extension-manager gnome-shell-extension-manager
    check_dpkg gnome-shell-ubuntu-extensions gnome-shell-ubuntu-extensions
    check_dpkg ibus-table-cangjie3 ibus-table-cangjie3
    check_dpkg libpinyin15 libpinyin15
    check_dpkg libchewing3 libchewing3
    validate_gnome_extensions
}

# GNOME-session-gated: CI has no session and skips cleanly; on a provisioned
# machine the reference extension set must be enabled and the dock disabled.
validate_gnome_extensions() {
    local dir
    dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    # shellcheck source=../../src/scripts/lib/gnome-session.sh
    source "$dir/../../src/scripts/lib/gnome-session.sh"

    if ! gnome_session_active 2>/dev/null; then
        pass gnome-extensions 'skipped: no GNOME session'
        return 0
    fi
    if ! command -v gnome-extensions >/dev/null 2>&1 || [[ ! -S "/run/user/$(id -u)/bus" ]]; then
        pass gnome-extensions 'skipped: gnome-extensions unavailable'
        return 0
    fi

    local extension missing=''
    for extension in \
        user-theme@gnome-shell-extensions.gcampax.github.com \
        drive-menu@gnome-shell-extensions.gcampax.github.com \
        ding@rastersoft.com \
        tiling-assistant@ubuntu.com \
        blur-my-shell@aunetx \
        ubuntu-appindicators@ubuntu.com; do
        if ! gnome-extensions list --enabled 2>/dev/null | grep -qx "$extension"; then
            missing="$missing $extension"
        fi
    done
    if [[ -z "$missing" ]]; then
        pass gnome-extensions 'reference set enabled'
    else
        fail gnome-extensions "not enabled:$missing"
    fi

    if gnome-extensions list --disabled 2>/dev/null | grep -qx ubuntu-dock@ubuntu.com; then
        pass gnome-dock-disabled 'ubuntu-dock@ubuntu.com disabled'
    else
        fail gnome-dock-disabled 'gnome-extensions disable ubuntu-dock@ubuntu.com'
    fi
}

validate_flatpak() {
    section 'Flatpak'
    if flatpak remotes 2>/dev/null | grep -q '^flathub'; then
        pass flathub-remote 'flathub'
    else
        fail flathub-remote 'flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo'
    fi
}
