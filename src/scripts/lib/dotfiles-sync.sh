#!/bin/bash

# Daily pull-to-update convergence for the standalone dotfiles clone
# (issue #108; end state pinned in garretpatten/dotfiles#54). Now invoked
# by lib/projects-sync.sh (issue #124) after the all-repo pull; the
# strict ff-only pull is a cheap no-op there but keeps the never-merge
# guard on the dotfiles clone. Requires
# lib/dotfiles-install.sh sourced alongside (dotfiles_root + the tier
# linkers). Fast-forward-only: a dirty clone, local commits, or a remote
# that cannot fast-forward skip the run with a notification and retry the
# next scheduled run — never stash, never reset, never force. Every
# handled outcome returns 0 so the timer stays quiet; failures surface
# through the log and the failure-only notification.

dotfiles_sync_log() {
    local log
    log="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles-sync.log"
    mkdir -p "$(dirname "$log")"
    printf '%s dotfiles-sync: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$log"
}

# Failure-only desktop notification. ~/.local_extras is re-read on every
# call so toggling DOTFILES_SYNC_NOTIFY=0 applies without re-provisioning;
# machines without notify-send (server, CI) log only.
dotfiles_sync_notify() {
    local summary="$1"
    local body="$2"
    local extras="$HOME/.local_extras"
    if [[ -f "$extras" ]]; then
        # shellcheck source=/dev/null
        . "$extras"
    fi
    if [[ "${DOTFILES_SYNC_NOTIFY:-1}" == "0" ]]; then
        return 0
    fi
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -u low "$summary" "$body"
    fi
}

# Skip the run without touching local state: log, notify, return 0. The
# caller decides to stop; the next scheduled run retries.
dotfiles_sync_skip() {
    local reason="$1"
    dotfiles_sync_log "skip: $reason"
    dotfiles_sync_notify 'dotfiles sync skipped' "$reason Fix the clone manually; the next scheduled run retries."
}

# dotfiles_sync [MANIFEST] = converge the machine against the clone, in
# order: fast-forward-only pull, pinned submodule update, idempotent
# relink pass (the config/dotfiles.sh logic), nvim plugin restore.
dotfiles_sync() {
    local manifest="${1:-}"
    local clone out

    if ! clone="$(dotfiles_root)"; then
        dotfiles_sync_log 'ERROR: cannot resolve or clone the dotfiles repo'
        dotfiles_sync_notify 'dotfiles sync failed' 'cannot resolve or clone the dotfiles repo'
        return 0
    fi
    dotfiles_sync_log "run: syncing $clone"

    # A dirty clone (tracked or untracked changes) never gets pulled over.
    if [[ -n "$(git -C "$clone" status --porcelain 2>/dev/null)" ]]; then
        dotfiles_sync_skip "$clone is dirty."
        return 0
    fi

    # Local commits beyond the last-known upstream: pulling would merge or
    # fail, so skip before trying.
    if git -C "$clone" rev-parse --abbrev-ref '@{upstream}' >/dev/null 2>&1 &&
        [[ "$(git -C "$clone" rev-list --count '@{upstream}..HEAD' 2>/dev/null)" != "0" ]]; then
        dotfiles_sync_skip "$clone has local commits."
        return 0
    fi

    # Fast-forward-only pull: a diverged remote or a network failure fails
    # here — skip, never merge and never force.
    if ! out="$(git -C "$clone" pull --ff-only 2>&1)"; then
        dotfiles_sync_log "pull failed: $out"
        dotfiles_sync_skip "$clone cannot fast-forward."
        return 0
    fi
    dotfiles_sync_log "pull: $out"

    # Pinned submodule update (never --remote) so obsidian-skills stays
    # current with the clone's recorded commits.
    if ! out="$(git -C "$clone" submodule update --init --recursive 2>&1)"; then
        dotfiles_sync_log "WARN: submodule update failed: $out"
        dotfiles_sync_notify 'dotfiles sync: submodules failed' "git submodule update failed in $clone"
    else
        dotfiles_sync_log 'submodules: pinned update applied'
    fi

    # Idempotent relink pass — the config/dotfiles.sh logic. Tier-1 links
    # need nothing after a pull; this covers newly added apps and the
    # opencode/ghostty hybrid entries.
    if ! link_dotfiles_xdg_config_dirs; then
        dotfiles_sync_log 'WARN: relink pass reported failures'
    fi
    if ! link_opencode_hybrid; then
        dotfiles_sync_log 'WARN: opencode relink reported failures'
    fi
    if ! link_ghostty_hybrid; then
        dotfiles_sync_log 'WARN: ghostty relink reported failures'
    fi
    remove_tmux_shim
    if [[ -n "$manifest" ]] && ! install_dotfiles_from_manifest "$manifest"; then
        dotfiles_sync_log 'WARN: manifest relink reported failures'
    fi
    dotfiles_sync_log 'relink: pass complete'

    # Plugin restore so plugins match the repo's lazy-lock.json pins.
    if command -v nvim >/dev/null 2>&1; then
        if ! out="$(nvim --headless '+Lazy! restore' +qa 2>&1)"; then
            dotfiles_sync_log "WARN: nvim Lazy restore failed: $out"
            dotfiles_sync_notify 'dotfiles sync: nvim restore failed' 'nvim Lazy restore failed; open nvim and check :Lazy'
        else
            dotfiles_sync_log 'nvim: Lazy restore complete'
        fi
    else
        dotfiles_sync_log 'nvim: not installed; skipped Lazy restore'
    fi

    dotfiles_sync_log 'done'
    return 0
}
