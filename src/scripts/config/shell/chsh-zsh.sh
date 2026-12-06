#!/bin/bash

# shellcheck source=../../lib/zsh-login.sh
source "$(dirname "$0")/../../lib/zsh-login.sh"
ensure_zshrc_login_safe
zsh_path="$(command -v zsh 2>/dev/null || true)"
# Compare the passwd entry, not $SHELL: the environment variable reflects
# the session that happens to be running (stale until re-login), while the
# passwd entry is the account state this script converges.
login_shell="$(getent passwd "$(id -un)" | cut -d: -f7)"
if [[ -n "$zsh_path" && "$login_shell" != "$zsh_path" ]] && zsh_login_safe "$zsh_path"; then
    # chsh run unprivileged prompts for the user password on stderr and blocks
    # on the TTY; hiding stderr makes the run look hung. Run it via sudo
    # instead (root chsh needs no auth), non-interactively when sudo
    # credentials are already cached from earlier provisioning steps. The
    # user operand is required: chsh without one changes the *current* user,
    # which under sudo is root, not the provisioning user.
    echo "Setting login shell to $zsh_path"
    if ! sudo -n chsh -s "$zsh_path" "$(id -un)" 2>/dev/null; then
        sudo chsh -s "$zsh_path" "$(id -un)" || true
    fi
fi
