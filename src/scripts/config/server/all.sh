#!/bin/bash

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/run.sh
source "$DIR/../../lib/run.sh"

run_script "$DIR/ufw-tailscale.sh"
run_script "$DIR/update-timer.sh"
run_script "$DIR/reboot-window.sh"
run_script "$DIR/maintenance-timer.sh"
run_script "$DIR/watchtower.sh"
run_script "$DIR/backup-crons.sh"
run_script "$DIR/files-sync.sh"
run_script "$DIR/opencode-gmail-mcp.sh"
run_script "$DIR/opencode-service.sh"
