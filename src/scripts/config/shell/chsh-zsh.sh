#!/bin/bash

# shellcheck source=../../lib/zsh-login.sh
source "$(dirname "$0")/../../lib/zsh-login.sh"
ensure_zshrc_login_safe
zsh_path="$(command -v zsh 2>/dev/null || true)"
if [[ -n "$zsh_path" && "$SHELL" != "$zsh_path" ]] && zsh_login_safe "$zsh_path"; then
    # chsh run unprivileged prompts for the user password on stderr and blocks
    # on the TTY; hiding stderr makes the run look hung. Run it via sudo
    # instead (root chsh needs no auth), non-interactively when sudo
    # credentials are already cached from earlier provisioning steps.
    echo "Setting login shell to $zsh_path"
    if ! sudo -n chsh -s "$zsh_path" 2>/dev/null; then
        sudo chsh -s "$zsh_path" || true
    fi
fi
