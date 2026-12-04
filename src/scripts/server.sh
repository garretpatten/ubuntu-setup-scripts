#!/bin/bash

# One-shot Ubuntu Server provisioning (issue #113): preflight, the server
# install tier (CLI + server.packages), the full config suite — GNOME
# parts skip cleanly headless — then the home-server extras last so ufw,
# docker, and tailscaled are ready when they run.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/env.sh
source "$DIR/lib/env.sh"
# shellcheck source=lib/run.sh
source "$DIR/lib/run.sh"
# shellcheck source=lib/dotfiles-install.sh
source "$DIR/lib/dotfiles-install.sh"
# shellcheck source=lib/zsh-login.sh
source "$DIR/lib/zsh-login.sh"

ensure_dotfiles_clone
ensure_zshrc_login_safe

run_script "$DIR/install/preflight/all.sh"
run_script "$DIR/config/system/all.sh"
run_script "$DIR/config/home/all.sh"
run_script "$DIR/install/server.sh"
run_script "$DIR/config/dev/all.sh"
run_script "$DIR/config/security/all.sh"
run_script "$DIR/config/shell/all.sh"
run_script "$DIR/config/server/all.sh"
