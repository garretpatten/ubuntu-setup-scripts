#!/usr/bin/env bash
# Verify tools and config outcomes after src/scripts/server.sh
# (server install tier + config suite + home-server extras).
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

export PATH="${HOME}/.cargo/bin:${HOME}/.local/bin:/usr/local/bin:${PATH}"

# shellcheck source=lib/validate-common.sh
source "$(dirname "$0")/lib/validate-common.sh"
# shellcheck source=lib/validate-installs-sections.sh
source "$(dirname "$0")/lib/validate-installs-sections.sh"
# shellcheck source=lib/validate-config-sections.sh
source "$(dirname "$0")/lib/validate-config-sections.sh"

validate_preflight
validate_cli_packages
validate_nvm
validate_dev
validate_security_cli
validate_pass_cli
validate_proton_drive_cli
validate_shell

validate_config_dotfiles
validate_config_tmux
validate_config_home
validate_config_home_files
validate_config_projects_sync

section 'System'
validate_config_system_core
validate_config_tty_palette
validate_config_apt_cooldown
validate_config_ufw

validate_config_git

validate_server_extras

finish_validation 'Server validation'
