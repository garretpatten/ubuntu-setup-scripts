#!/bin/bash

rmdir "$HOME/Music" 2>/dev/null || true
rmdir "$HOME/Public" 2>/dev/null || true
rmdir "$HOME/Templates" 2>/dev/null || true
mkdir -p "$HOME/AppImages" "$HOME/Hacking" "$HOME/Projects/opensource" "$HOME/Projects/personal"

# Pin the removed XDG dirs to $HOME so xdg-user-dirs-update does not
# recreate them on login; preserve the rest of the file (xdg-user-dirs
# only fills in missing keys, so explicit values survive rewrites).
user_dirs_file="$HOME/.config/user-dirs.dirs"
mkdir -p "$HOME/.config"
pin_xdg_user_dir() {
    local key="$1"
    if [[ -f "$user_dirs_file" ]] && grep -q "^XDG_${key}_DIR=" "$user_dirs_file"; then
        sed -i "s|^XDG_${key}_DIR=.*|XDG_${key}_DIR=\"\$HOME/\"|" "$user_dirs_file"
    else
        # shellcheck disable=SC2016  # "$HOME" is literal output, not an expansion
        printf 'XDG_%s_DIR="$HOME/"\n' "$key" >>"$user_dirs_file"
    fi
}
pin_xdg_user_dir MUSIC
pin_xdg_user_dir PUBLICSHARE
pin_xdg_user_dir TEMPLATES

if [[ -d "$HOME/Scripts" ]]; then
    chmod 755 "$HOME/Scripts" || true
fi
if [[ -d "$HOME/Hacking" ]]; then
    chmod 700 "$HOME/Hacking" || true
fi
