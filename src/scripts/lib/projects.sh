#!/bin/bash

# Provisioning helpers for garretpatten's project repositories.

# ensure_system_scripts_clone = clone (once) the system-scripts checkout that
# provides git-scripts/clone-all.sh. Overrides are for tests: point
# SYSTEM_SCRIPTS_REPO at a local seed repo, or SYSTEM_SCRIPTS_HOME at a
# pre-seeded checkout to skip cloning entirely.
ensure_system_scripts_clone() {
    local target="${SYSTEM_SCRIPTS_HOME:-$HOME/Projects/system-scripts}"
    local repo="${SYSTEM_SCRIPTS_REPO:-https://github.com/garretpatten/system-scripts.git}"

    [[ -d "$target" ]] && return 0
    mkdir -p "$(dirname "$target")"
    echo "==> Cloning system-scripts into $target..." >&2
    git clone "$repo" "$target" >&2 || return 1
}

# run_clone_all = ensure the system-scripts checkout exists, then delegate to
# its git-scripts/clone-all.sh: it lists every non-archived GitHub repository
# for the account and clones the ones missing from ~/Projects, so the setup
# scripts never maintain their own repository list. GITHUB_TOKEN (when
# exported) unlocks private repositories; clone-all.sh skips what already
# exists and logs failures without aborting the whole run.
run_clone_all() {
    ensure_system_scripts_clone || return 1

    local scripts_home="${SYSTEM_SCRIPTS_HOME:-$HOME/Projects/system-scripts}"
    local clone_all="$scripts_home/git-scripts/clone-all.sh"
    if [[ ! -f "$clone_all" ]]; then
        echo "ERROR: $clone_all not found" >&2
        return 1
    fi

    # clone-all.sh prompts for a username when none is set; pin it so
    # provisioning never blocks on an interactive prompt.
    GITHUB_USERNAME="${GITHUB_USERNAME:-garretpatten}"
    PROJECTS_DIR="${PROJECTS_DIR:-$HOME/Projects}"
    export GITHUB_USERNAME PROJECTS_DIR
    bash "$clone_all"
}
