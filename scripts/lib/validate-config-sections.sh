#!/usr/bin/env bash
# Shared config validation sections used by validate-config*.sh.
# Sourcing scripts are expected to source validate-common.sh first.

# Literal "$HOME" appears on purpose in expected-value strings (XDG pin
# checks); SC2016 would flag every one of them.
# shellcheck disable=SC2016

validate_config_dotfiles() {
    section 'Dotfiles'
    check_clone_path dotfiles-nvim "$HOME/.config/nvim"
    check_clone_path dotfiles-fastfetch "$HOME/.config/fastfetch"
    check_clone_path dotfiles-btop "$HOME/.config/btop"
    check_clone_path dotfiles-zellij "$HOME/.config/zellij"
    check_clone_path dotfiles-tmux "$HOME/.config/tmux"
    check_clone_path dotfiles-zsh "$HOME/.config/zsh"
    check_clone_path dotfiles-zsh-ubuntu "$HOME/.config/zsh/ubuntu.zsh"
    check_clone_path dotfiles-alacritty "$HOME/.config/alacritty"
    check_clone_path dotfiles-kitty "$HOME/.config/kitty"
    check_clone_path dotfiles-lazygit "$HOME/.config/lazygit"
    check_clone_path dotfiles-yazi "$HOME/.config/yazi"
    check_clone_path dotfiles-uv "$HOME/.config/uv"
    check_clone_path dotfiles-pip "$HOME/.config/pip"
    check_clone_path dotfiles-oh-my-posh "$HOME/.config/oh-my-posh"
    check_clone_path dotfiles-githooks "$HOME/.config/githooks"
    check_path dotfiles-ghostty-entry "$HOME/.config/ghostty/config"
    check_clone_path dotfiles-ghostty-themes "$HOME/.config/ghostty/themes"
    if grep -q "config/ghostty/base.conf" "$HOME/.config/ghostty/config" 2>/dev/null; then
        pass dotfiles-ghostty-includes 'entry config-file-includes the clone base'
    else
        fail dotfiles-ghostty-includes 'expected config-file base.conf in ~/.config/ghostty/config'
    fi
    check_clone_path dotfiles-opencode-agents "$HOME/.config/opencode/AGENTS.md"
    check_clone_path dotfiles-opencode-commands "$HOME/.config/opencode/commands"
    check_clone_path dotfiles-opencode-jsonc "$HOME/.config/opencode/opencode.jsonc"
    check_clone_path dotfiles-opencode-skills "$HOME/.config/opencode/skills"
    check_clone_path dotfiles-opencode-cli "$HOME/.config/opencode/cli.json"
    validate_config_cooldown_configs
}

validate_config_cooldown_configs() {
    section 'Package cooldown configs'
    check_clone_path cooldown-npmrc "$HOME/.npmrc"
    check_path cooldown-pip-conf "$HOME/.config/pip/pip.conf"
    check_path cooldown-uv-toml "$HOME/.config/uv/uv.toml"
    check_clone_path cooldown-cargo-config "$HOME/.cargo/config.toml"
    if grep -q 'min-release-age=7' "$HOME/.npmrc" 2>/dev/null; then
        pass cooldown-npmrc-age 'min-release-age=7 in ~/.npmrc'
    else
        fail cooldown-npmrc-age 'expected min-release-age=7 in ~/.npmrc'
    fi
    if grep -q 'uploaded-prior-to' "$HOME/.config/pip/pip.conf" 2>/dev/null; then
        pass cooldown-pip-age 'uploaded-prior-to in ~/.config/pip/pip.conf'
    else
        fail cooldown-pip-age 'expected uploaded-prior-to in ~/.config/pip/pip.conf'
    fi
    if grep -q 'exclude-newer' "$HOME/.config/uv/uv.toml" 2>/dev/null; then
        pass cooldown-uv-age 'exclude-newer in ~/.config/uv/uv.toml'
    else
        fail cooldown-uv-age 'expected exclude-newer in ~/.config/uv/uv.toml'
    fi
    if grep -q 'global-min-publish-age' "$HOME/.cargo/config.toml" 2>/dev/null; then
        pass cooldown-cargo-age 'global-min-publish-age in ~/.cargo/config.toml'
    else
        fail cooldown-cargo-age 'expected global-min-publish-age in ~/.cargo/config.toml'
    fi
    check_path cooldown-bundle-config "$HOME/.bundle/config"
    if grep -q 'BUNDLE_COOLDOWN' "$HOME/.bundle/config" 2>/dev/null; then
        pass cooldown-bundle-age 'BUNDLE_COOLDOWN in ~/.bundle/config'
    else
        fail cooldown-bundle-age 'expected BUNDLE_COOLDOWN in ~/.bundle/config'
    fi
}

validate_config_tmux() {
    section 'Tmux'
    check_path tmux-tpm "$HOME/.config/tmux/plugins/tpm/tpm"
    check_path tmux-plugin-resurrect "$HOME/.config/tmux/plugins/tmux-resurrect"
    check_path tmux-plugin-continuum "$HOME/.config/tmux/plugins/tmux-continuum"
    check_clone_path tmux-config "$HOME/.config/tmux/tmux.conf"
    if [[ -e "$HOME/.tmux.conf" ]]; then
        fail tmux-shim-retired "$HOME/.tmux.conf should not exist"
    else
        pass tmux-shim-retired 'tmux reads ~/.config/tmux/tmux.conf'
    fi
}

validate_config_home() {
    section 'Home layout'
    check_path screenshots-dir "$HOME/Pictures/Screenshots"
    check_path projects-personal "$HOME/Projects/personal"
    check_path hacking-dir "$HOME/Hacking"
    check_path wallpaper "$HOME/.local/share/backgrounds/2026-06-05-20-22-40-trees-and-greenery-forest.png"
    check_path user-dirs "$HOME/.config/user-dirs.dirs"
    if grep -qF 'XDG_MUSIC_DIR="$HOME/"' "$HOME/.config/user-dirs.dirs" 2>/dev/null; then
        pass user-dirs-music 'XDG_MUSIC_DIR="$HOME/"'
    else
        fail user-dirs-music 'expected XDG_MUSIC_DIR="$HOME/" in ~/.config/user-dirs.dirs'
    fi
    if grep -qF 'XDG_TEMPLATES_DIR="$HOME/"' "$HOME/.config/user-dirs.dirs" 2>/dev/null; then
        pass user-dirs-templates 'XDG_TEMPLATES_DIR="$HOME/"'
    else
        fail user-dirs-templates 'expected XDG_TEMPLATES_DIR="$HOME/" in ~/.config/user-dirs.dirs'
    fi
    if grep -qF 'XDG_PUBLICSHARE_DIR="$HOME/"' "$HOME/.config/user-dirs.dirs" 2>/dev/null; then
        pass user-dirs-publicshare 'XDG_PUBLICSHARE_DIR="$HOME/"'
    else
        fail user-dirs-publicshare 'expected XDG_PUBLICSHARE_DIR="$HOME/" in ~/.config/user-dirs.dirs'
    fi
}

# Home shell files provisioned from the dotfiles clone.
validate_config_home_files() {
    section 'Home shell files'
    check_clone_path zshrc "$HOME/.zshrc"
    check_clone_path zshenv "$HOME/.zshenv"
    check_clone_path vimrc "$HOME/.vimrc"
    # The account's login shell (config/shell/chsh-zsh.sh). Compare the
    # passwd entry, not $SHELL: the variable holds the session's shell and
    # stays stale until re-login. Skipped without zsh (config-only runs on
    # images without the install tier).
    local zsh_bin login_shell
    zsh_bin="$(command -v zsh 2>/dev/null || true)"
    login_shell="$(getent passwd "$(id -un)" | cut -d: -f7)"
    if [[ -z "$zsh_bin" ]]; then
        pass login-shell 'skipped: zsh not installed'
    elif [[ "$login_shell" == "$zsh_bin" ]]; then
        pass login-shell "login shell $login_shell"
    else
        fail login-shell "login shell is ${login_shell:-unset}; chsh -s $zsh_bin $(id -un)"
    fi
}

# Daily projects sync (issue #124, replacing the dotfiles-only timer from
# issue #108). The launcher and user units are provisioned files, checked
# unconditionally; the enabled check needs a user systemd session and skips
# cleanly headless, like the GNOME sections. The dotfiles-only timer must
# be gone: the rename retires its units and launcher on every machine.
validate_config_projects_sync() {
    section 'Projects daily sync'
    check_path projects-sync-launcher "$HOME/.local/bin/projects-sync"
    check_path projects-sync-service "$HOME/.config/systemd/user/projects-sync.service"
    check_path projects-sync-timer "$HOME/.config/systemd/user/projects-sync.timer"
    if ! command -v systemctl >/dev/null 2>&1 ||
        ! systemctl --user is-system-running >/dev/null 2>&1; then
        pass projects-sync-timer-enabled 'skipped: no user systemd session'
    elif systemctl --user is-enabled projects-sync.timer >/dev/null 2>&1; then
        pass projects-sync-timer-enabled 'projects-sync.timer enabled'
    else
        fail projects-sync-timer-enabled 'systemctl --user enable --now projects-sync.timer'
    fi
    if [[ -e "$HOME/.local/bin/dotfiles-sync" ||
        -e "$HOME/.config/systemd/user/dotfiles-sync.service" ]]; then
        fail dotfiles-sync-retired 'dotfiles-sync launcher/units still present; delete them'
    else
        pass dotfiles-sync-retired 'dotfiles-sync launcher and units retired'
    fi
}

validate_config_git() {
    section 'Git'
    credential_helper="/usr/share/doc/git/contrib/credential/libsecret/git-credential-libsecret"
    check_path git-credential-libsecret "$credential_helper"
    if git config --global --get credential.helper 2>/dev/null | grep -Fq "$credential_helper"; then
        pass git-credential-helper 'ready for next commit (name and PAT at push)'
    else
        fail git-credential-helper "git config --global credential.helper $credential_helper"
    fi
    if git config --global --get core.hooksPath >/dev/null 2>&1; then
        pass git-hooks-path "$(git config --global --get core.hooksPath)"
    else
        fail git-hooks-path 'git config --global core.hooksPath'
    fi
    # Signing config (config/dev/gitconfig.sh): a fresh machine gets a
    # placeholder signing key and unsigned commits until the per-machine
    # GPG key is created. The failure mode to catch is commit.gpgsign
    # enabled without a working key — every commit would fail.
    if [[ -n "$(git config --global --get user.signingkey 2>/dev/null)" ]]; then
        pass git-signingkey 'user.signingkey set'
    else
        fail git-signingkey 'git config --global user.signingkey'
    fi
    if [[ "$(git config --global --get commit.gpgsign 2>/dev/null)" != 'true' ]]; then
        pass git-commit-signing 'signing off until a working key is configured'
    elif echo test |
        gpg --batch --yes --clearsign -u "$(git config --global user.signingkey)" >/dev/null 2>&1; then
        pass git-commit-signing 'commit.gpgsign true (signing key works)'
    else
        fail git-commit-signing 'commit.gpgsign true but the signing key cannot sign'
    fi
    # The gh CLI per-URL override must be gone: the global libsecret helper
    # serves github.com/gist.github.com, so one keyring credential covers
    # every repo (config/dev/gitconfig.sh).
    if git config --global --get-all credential.https://github.com.helper 2>/dev/null |
        grep -qxF '!/usr/bin/gh auth git-credential'; then
        fail git-gh-helper 'gh auth git-credential override still set for https://github.com'
    else
        pass git-gh-helper 'libsecret serves https://github.com (no gh override)'
    fi
}

validate_config_ufw() {
    if sudo ufw status 2>/dev/null | grep -qi 'Status: active'; then
        pass ufw-active 'ufw enabled'
    else
        fail ufw-active 'ufw status active'
    fi
}

validate_config_system_core() {
    check_path logind-lid /etc/systemd/logind.conf.d/50-lid.conf
    check_path sysctl-keepalive /etc/sysctl.d/99-tcp-keepalive.conf
    if [[ -f /etc/default/apport ]] && grep -q '^enabled=0' /etc/default/apport; then
        pass apport-disabled /etc/default/apport
    else
        fail apport-disabled 'enabled=0 in /etc/default/apport'
    fi
}

# TTY gruvbox palette (config/system/tty-gruvbox-palette.sh).
validate_config_tty_palette() {
    check_path tty-palette /etc/vtrgb-gruvbox
    check_path tty-palette-unit /etc/systemd/system/console-gruvbox.service
    if systemctl is-enabled console-gruvbox.service >/dev/null 2>&1; then
        pass tty-palette-enabled 'console-gruvbox.service enabled'
    else
        fail tty-palette-enabled 'console-gruvbox.service not enabled'
    fi
}

validate_config_gnome_workspaces() {
    local dir
    dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    # shellcheck source=../../src/scripts/lib/gnome-session.sh
    source "$dir/../../src/scripts/lib/gnome-session.sh"

    if ! gnome_session_active 2>/dev/null; then
        pass gnome-workspaces 'skipped: no GNOME session'
        return 0
    fi
    if ! command -v gsettings >/dev/null 2>&1 || [[ ! -S "/run/user/$(id -u)/bus" ]]; then
        pass gnome-workspaces 'skipped: gsettings unavailable'
        return 0
    fi

    section 'GNOME workspaces'

    if [[ "$(gsettings get org.gnome.mutter dynamic-workspaces 2>/dev/null)" == 'false' ]]; then
        pass workspaces-static 'dynamic-workspaces false'
    else
        fail workspaces-static 'expected org.gnome.mutter dynamic-workspaces false'
    fi

    if [[ "$(gsettings get org.gnome.desktop.wm.preferences num-workspaces 2>/dev/null)" == '6' ]]; then
        pass workspaces-count 'num-workspaces 6'
    else
        fail workspaces-count 'expected org.gnome.desktop.wm.preferences num-workspaces 6'
    fi

    local i missing=''
    for i in 1 2 3 4 5 6; do
        if ! gsettings get org.gnome.desktop.wm.keybindings "switch-to-workspace-$i" 2>/dev/null | grep -qF "<Control>$i"; then
            missing="$missing $i"
        fi
    done
    if [[ -z "$missing" ]]; then
        pass workspace-keybindings 'switch-to-workspace-1..6 -> Ctrl+1..6'
    else
        fail workspace-keybindings "missing Ctrl bindings for workspace(s):$missing"
    fi
}

# GNOME-session-gated value checks (CI has no session and skips cleanly).
# Expected values mirror the reference machine's dconf dump.
validate_config_gnome_settings() {
    local dir
    dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    # shellcheck source=../../src/scripts/lib/gnome-session.sh
    source "$dir/../../src/scripts/lib/gnome-session.sh"

    if ! gnome_session_active 2>/dev/null; then
        pass gnome-settings 'skipped: no GNOME session'
        return 0
    fi
    if ! command -v gsettings >/dev/null 2>&1 || [[ ! -S "/run/user/$(id -u)/bus" ]]; then
        pass gnome-settings 'skipped: gsettings unavailable'
        return 0
    fi

    section 'GNOME settings'
    check_gsetting gnome-clock-format org.gnome.desktop.interface clock-format "'24h'"
    check_gsetting gnome-gtk-theme org.gnome.desktop.interface gtk-theme "'Yaru-blue-dark'"
    check_gsetting gnome-button-layout org.gnome.desktop.wm.preferences button-layout "':minimize,maximize,close'"
    check_gsetting gnome-idle-delay org.gnome.desktop.session idle-delay 'uint32 0'
    check_gsetting gnome-power-idle-dim org.gnome.settings-daemon.plugins.power idle-dim 'false'
    check_gsetting gnome-power-ac-type org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type "'nothing'"
    check_gsetting gnome-break-eyesight org.gnome.desktop.break-reminders.eyesight play-sound 'true'
    check_gsetting gnome-break-interval org.gnome.desktop.break-reminders.movement interval-seconds 'uint32 1800'
    check_gsetting gnome-screen-time org.gnome.desktop.screen-time-limits daily-limit-seconds 'uint32 28800'
    check_gsetting gnome-location org.gnome.system.location enabled 'false'

    local wallpaper_uri
    wallpaper_uri="$(gsettings get org.gnome.desktop.background picture-uri 2>/dev/null)"
    if [[ "$wallpaper_uri" == *"file://$HOME/.local/share/backgrounds/"* ]]; then
        pass gnome-wallpaper "$wallpaper_uri"
    else
        fail gnome-wallpaper "picture-uri should point into $HOME/.local/share/backgrounds/"
    fi
}

# GDM greeter wallpaper + login-session apps (issue #86). Session-gated
# like 'GNOME settings' so non-GNOME CI skips cleanly.
validate_config_login_session() {
    local dir
    dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    # shellcheck source=../../src/scripts/lib/gnome-session.sh
    source "$dir/../../src/scripts/lib/gnome-session.sh"

    if ! gnome_session_active 2>/dev/null; then
        pass login-session 'skipped: no GNOME session'
        return 0
    fi
    if ! command -v gsettings >/dev/null 2>&1 || [[ ! -S "/run/user/$(id -u)/bus" ]]; then
        pass login-session 'skipped: gsettings unavailable'
        return 0
    fi

    section 'Login session'

    # Part 1: GDM greeter wallpaper.
    check_dpkg gdm-glib-tools libglib2.0-dev-bin

    local theme_link
    theme_link="$(readlink -f /usr/share/gnome-shell/gdm-theme.gresource 2>/dev/null)"
    if [[ "$theme_link" == '/usr/local/share/gnome-shell/theme/Custom/'* ]]; then
        pass gdm-theme-link "$theme_link"
    else
        fail gdm-theme-link 'gdm-theme.gresource should resolve under /usr/local/share/gnome-shell/theme/Custom/'
    fi

    check_path gdm-wallpaper-snapshot /usr/local/share/backgrounds/garret-wallpaper.png

    if [[ -n "$theme_link" ]] && command -v gresource >/dev/null 2>&1 &&
        gresource list "$theme_link" 2>/dev/null | grep -qx '/org/gnome/shell/theme/wallpaper.png'; then
        pass gdm-wallpaper-resource '/org/gnome/shell/theme/wallpaper.png in the greeter theme'
    else
        fail gdm-wallpaper-resource "gresource list: /org/gnome/shell/theme/wallpaper.png in ${theme_link:-missing theme}"
    fi

    # Part 2: auto-start apps on fixed workspaces.
    check_gsetting gnome-auto-move-apps org.gnome.shell.extensions.auto-move-windows application-list "['com.mitchellh.ghostty.desktop:1', 'brave-browser.desktop:2', 'com.brave.Browser.desktop:2', 'brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default.desktop:3', 'grok-bot.desktop:3', 'obsidian_obsidian.desktop:4', 'signal-desktop.desktop:5']"

    local enabled_extensions
    enabled_extensions="$(gsettings get org.gnome.shell enabled-extensions 2>/dev/null)"
    if [[ "$enabled_extensions" == *'auto-move-windows@gnome-shell-extensions.gcampax.github.com'* ]]; then
        pass gnome-auto-move-enabled "$enabled_extensions"
    else
        fail gnome-auto-move-enabled 'org.gnome.shell enabled-extensions should contain auto-move-windows@gnome-shell-extensions.gcampax.github.com'
    fi

    local app missing='' with_codes=''
    for app in \
        com.mitchellh.ghostty.desktop \
        brave-browser.desktop \
        brave-ggjocahimgaohmigbfhghnlfcnjemagj-Default.desktop \
        grok-bot.desktop \
        obsidian_obsidian.desktop \
        signal-desktop.desktop; do
        if [[ ! -f "$HOME/.config/autostart/$app" ]]; then
            missing="$missing $app"
        elif grep -qE '^Exec=.*%[UuFf]' "$HOME/.config/autostart/$app"; then
            with_codes="$with_codes $app"
        fi
    done
    if [[ -z "$missing" ]]; then
        pass login-autostart-entries "6 entries in $HOME/.config/autostart"
    else
        fail login-autostart-entries "missing autostart entries:$missing"
    fi
    if [[ -z "$with_codes" ]]; then
        pass login-autostart-exec-codes 'no field codes in Exec lines'
    else
        fail login-autostart-exec-codes "field codes remain in:$with_codes"
    fi
}

validate_config_system() {
    section 'System'
    validate_config_ufw
    validate_config_system_core
    validate_config_tty_palette
}

# Home-server extras (issue #113): validated after src/scripts/server.sh.
validate_server_extras() {
    section 'Server extras'
    check_dpkg needrestart needrestart
    if sudo ufw status 2>/dev/null | grep -q 'tailscale0'; then
        pass ufw-tailscale 'inbound allowed on tailscale0'
    else
        fail ufw-tailscale 'ufw allow in on tailscale0'
    fi
    check_path reboot-window-guard /usr/local/sbin/server-reboot-window
    check_path reboot-window-service /etc/systemd/system/reboot-window.service
    check_path reboot-window-timer /etc/systemd/system/reboot-window.timer
    if systemctl is-enabled reboot-window.timer >/dev/null 2>&1; then
        pass reboot-window-timer-enabled 'reboot-window.timer enabled'
    else
        fail reboot-window-timer-enabled 'systemctl is-enabled reboot-window.timer'
    fi
    check_path server-maintenance-service /etc/systemd/system/server-maintenance.service
    check_path server-maintenance-timer /etc/systemd/system/server-maintenance.timer
    if systemctl is-enabled server-maintenance.timer >/dev/null 2>&1; then
        pass server-maintenance-timer-enabled 'server-maintenance.timer enabled'
    else
        fail server-maintenance-timer-enabled 'systemctl is-enabled server-maintenance.timer'
    fi
    check_path server-update-service /etc/systemd/system/server-update.service
    check_path server-update-timer /etc/systemd/system/server-update.timer
    if systemctl is-enabled server-update.timer >/dev/null 2>&1; then
        pass server-update-timer-enabled 'server-update.timer enabled'
    else
        fail server-update-timer-enabled 'systemctl is-enabled server-update.timer'
    fi
    if sudo docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx watchtower; then
        pass watchtower-container 'docker container watchtower'
    else
        fail watchtower-container 'docker container: watchtower'
    fi
    check_path backup-mount-helper "$HOME/.local/bin/ensure-t7-shield-mounted.sh"
    if crontab -l 2>/dev/null | grep -qF 'run-all.sh --upload-proton'; then
        pass backup-cron 'weekly backup-manager crontab entry'
    else
        fail backup-cron 'crontab: run-all.sh --upload-proton entry missing'
    fi
    if crontab -l 2>/dev/null | grep -qF 'ensure-t7-shield-mounted.sh'; then
        pass backup-mount-cron 'pre-backup T7 Shield mount crontab entry'
    else
        fail backup-mount-cron 'crontab: ensure-t7-shield-mounted.sh entry missing'
    fi
    if crontab -l 2>/dev/null | grep -Eq '^USER[[:space:]]*='; then
        pass backup-cron-user 'crontab sets USER (backup-manager probes /media/$USER)'
    else
        fail backup-cron-user 'crontab: USER assignment missing'
    fi
    # Weekly Files Sync (Proton Drive folders to the T7 Shield SSD):
    # launcher and user units are provisioned files; the enabled check
    # needs a user systemd session and skips cleanly headless.
    check_path files-sync-launcher "$HOME/.local/bin/files-sync"
    check_path files-sync-service "$HOME/.config/systemd/user/files-sync.service"
    check_path files-sync-timer "$HOME/.config/systemd/user/files-sync.timer"
    if ! command -v systemctl >/dev/null 2>&1 ||
        ! systemctl --user is-system-running >/dev/null 2>&1; then
        pass files-sync-timer-enabled 'skipped: no user systemd session'
    elif systemctl --user is-enabled files-sync.timer >/dev/null 2>&1; then
        pass files-sync-timer-enabled 'files-sync.timer enabled'
    else
        fail files-sync-timer-enabled 'systemctl --user enable --now files-sync.timer'
    fi
    # OpenCode automations (dotfiles config/opencode/scripts/) depend on
    # the machine-local gmail MCP server and a boot-persistent service.
    check_path opencode-gmail-mcp-config /etc/opencode/opencode.jsonc
    if grep -q 'gmailmcp.googleapis.com' /etc/opencode/opencode.jsonc 2>/dev/null; then
        pass opencode-gmail-server 'gmail MCP server in /etc/opencode/opencode.jsonc'
    else
        fail opencode-gmail-server 'gmail server missing from /etc/opencode/opencode.jsonc'
    fi
    check_path opencode-service-unit "$HOME/.config/systemd/user/opencode.service"
    if ! command -v systemctl >/dev/null 2>&1 ||
        ! systemctl --user is-system-running >/dev/null 2>&1; then
        pass opencode-service-enabled 'skipped: no user systemd session'
    elif systemctl --user is-enabled opencode.service >/dev/null 2>&1; then
        pass opencode-service-enabled 'opencode.service user unit enabled'
    else
        fail opencode-service-enabled 'systemctl --user enable --now opencode.service'
    fi
    # Self-healing supervision: the reconcile timer re-applies the
    # Automation Health reconcile whenever the unit has drifted.
    check_path opencode-reconcile-helper "$HOME/.local/bin/opencode-reconcile"
    check_path opencode-reconcile-service "$HOME/.config/systemd/user/opencode-reconcile.service"
    check_path opencode-reconcile-timer "$HOME/.config/systemd/user/opencode-reconcile.timer"
    if ! command -v systemctl >/dev/null 2>&1 ||
        ! systemctl --user is-system-running >/dev/null 2>&1; then
        pass opencode-reconcile-timer-enabled 'skipped: no user systemd session'
    elif systemctl --user is-enabled opencode-reconcile.timer >/dev/null 2>&1; then
        pass opencode-reconcile-timer-enabled 'opencode-reconcile.timer enabled'
    else
        fail opencode-reconcile-timer-enabled 'systemctl --user enable --now opencode-reconcile.timer'
    fi
}
