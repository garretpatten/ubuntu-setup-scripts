#!/bin/bash

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/env.sh
source "$DIR/../lib/env.sh"
# shellcheck source=../lib/download.sh
source "$DIR/../lib/download.sh"
# shellcheck source=../lib/dotfiles-install.sh
source "$DIR/../lib/dotfiles-install.sh"

link_dotfiles_xdg_config_dirs
link_opencode_hybrid
link_ghostty_hybrid
install_dotfiles_from_manifest "$DIR/dotfiles.manifest"
remove_tmux_shim
