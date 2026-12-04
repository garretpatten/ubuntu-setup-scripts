#!/usr/bin/env bash
# Verify config outcomes after master.sh / run-install.sh all + run-config.sh.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

# shellcheck source=lib/validate-common.sh
source "$(dirname "$0")/lib/validate-common.sh"
# shellcheck source=lib/validate-config-sections.sh
source "$(dirname "$0")/lib/validate-config-sections.sh"

validate_config_dotfiles
validate_config_tmux
validate_config_home
validate_config_home_files
validate_config_dotfiles_sync
validate_config_git
validate_config_system
validate_config_apt_cooldown
validate_config_gnome_workspaces
validate_config_gnome_settings
validate_config_login_session

finish_validation 'Config validation'
