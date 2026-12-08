#!/bin/bash

# Daily projects sync (issue #124; replaces the dotfiles-only timer from
# issue #108). Every repo in ~/Projects converges via system-scripts'
# git-scripts/sync-all.sh — the exact script `npm run git:sync-all` wraps,
# invoked directly so the systemd user unit needs no nvm/npm on PATH. After
# the all-repo pull, dotfiles_sync still runs: sync-all does not do pinned
# submodule updates, the relink pass, or the nvim Lazy restore, and its
# strict never-merge guard keeps protecting the dotfiles clone. Requires
# lib/projects.sh (ensure_system_scripts_clone) and lib/dotfiles-sync.sh
# (dotfiles_sync) sourced alongside. Failures are best-effort: a repo that
# cannot sync or a missing bootstrap never blocks the dotfiles convergence,
# and every handled outcome returns 0 so the timer stays quiet.

projects_sync_log() {
    local log
    log="${XDG_STATE_HOME:-$HOME/.local/state}/projects-sync.log"
    mkdir -p "$(dirname "$log")"
    printf '%s projects-sync: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$log"
}

# Failure-only desktop notification. ~/.local_extras is re-read on every
# call so toggling PROJECTS_SYNC_NOTIFY=0 applies without re-provisioning;
# machines without notify-send (server, CI) log only.
projects_sync_notify() {
    local summary="$1"
    local body="$2"
    local extras="$HOME/.local_extras"
    if [[ -f "$extras" ]]; then
        # shellcheck source=/dev/null
        . "$extras"
    fi
    if [[ "${PROJECTS_SYNC_NOTIFY:-1}" == "0" ]]; then
        return 0
    fi
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -u low "$summary" "$body"
    fi
}

# projects_sync [MANIFEST] = converge the machine nightly, in order: ensure
# the system-scripts checkout, pull every repo in ~/Projects through its
# sync-all.sh, then run the dotfiles convergence job (pinned submodules,
# relink pass, nvim restore). sync-all's per-repo outcomes (dirty clone,
# missing origin, failed pull) are logged and notified here but never block
# the rest; the dotfiles job logs to its own dotfiles-sync.log.
projects_sync() {
    local manifest="${1:-}"
    local scripts_home sync_all out

    if ensure_system_scripts_clone; then
        scripts_home="${SYSTEM_SCRIPTS_HOME:-$HOME/Projects/system-scripts}"
        sync_all="$scripts_home/git-scripts/sync-all.sh"
        if [[ -f "$sync_all" ]]; then
            projects_sync_log "run: sync-all $HOME/Projects"
            # The projects dir is passed explicitly: sync-all prompts
            # interactively when it must discover it, and the timer must
            # never block on a prompt.
            if out="$(bash "$sync_all" "$HOME/Projects" 2>&1)"; then
                projects_sync_log 'sync-all: ok'
            else
                projects_sync_log "sync-all failed: $out"
                projects_sync_notify 'projects sync: some repos failed' \
                    'sync-all could not update every repo; details in projects-sync.log.'
            fi
        else
            projects_sync_log "ERROR: $sync_all not found"
            projects_sync_notify 'projects sync failed' \
                'sync-all script missing from the system-scripts clone'
        fi
    else
        projects_sync_log 'ERROR: cannot resolve or clone the system-scripts repo'
        projects_sync_notify 'projects sync failed' \
            'cannot resolve or clone the system-scripts repo'
    fi

    # Dotfiles convergence after the all-repo pull: pinned submodules,
    # relink pass, nvim restore. The ff-only pull is a cheap no-op now but
    # keeps the strict never-merge guard on the dotfiles clone.
    dotfiles_sync "$manifest"

    return 0
}
