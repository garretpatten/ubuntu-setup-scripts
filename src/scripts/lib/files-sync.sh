#!/bin/bash

# Weekly Files Sync job (sourced; run from ~/.local/bin/files-sync,
# provisioned by config/server/files-sync.sh). Copy-only sync of the
# configured Proton Drive folders (/my-files/<Folder>) down to the T7
# Shield SSD: every file under a synced folder must also exist at
# <dest-root>/<Folder>/<same path> with the same size, so anything
# uploaded to Proton Drive from any machine gains a second copy on the
# SSD. It never deletes or overwrites — a file removed from Proton Drive
# by mistake survives on the SSD, and a size conflict downloads the
# Proton version beside the SSD copy with a dated suffix instead of
# clobbering it. Comparison is by path and size only: exFAT keeps
# two-second timestamps, so modification times cannot be trusted.
#
# The job is deterministic bash + jq around the official proton-drive CLI
# (already installed by apps/proton-drive-cli.sh; backup-manager proves
# the headless sign-in). The CLI session uses
# PROTON_DRIVE_CREDENTIALS_STORE=unsafe_file by default — the same store
# backup-manager's .env configures — so one sign-in serves both jobs.
# Each download lands in a staging dir on the SSD and is renamed into
# place only after its size matches the manifest, so a half-finished
# download is never mistaken for a good copy; missing files download in
# chunks of FILES_SYNC_CHUNK remote paths per CLI call (backup-manager's
# proven pattern), and one failed chunk never blocks the rest. IDE and
# VCS junk folders — .git, node_modules, .metadata (Eclipse workspaces)
# — are never walked (FILES_SYNC_SKIP_DIRS): each splits a single project
# into hundreds or thousands of two-character or per-package folders —
# thousands of API listings per walk for regenerable or already-preserved
# content. Proton Docs and Sheets (application/vnd.proton.* media
# types) cannot be exported by the CLI at all: the walk counts them as
# docsSkipped instead of failing on them every week — they exist only in
# Proton, never on the SSD.
#
# Runtime knobs (override in ~/.server-extras, re-read every run by the
# launcher, like the reboot guard):
#   FILES_SYNC_BIN           CLI binary (default: proton-drive on PATH)
#   FILES_SYNC_MOUNT         mountpoint to verify (default: /media/$USER/T7 Shield)
#   FILES_SYNC_DEST_ROOT     SSD copy root (default: $FILES_SYNC_MOUNT/Garret)
#   FILES_SYNC_FOLDERS       Proton Drive folders to sync (default: Books Documents)
#   FILES_SYNC_SKIP_DIRS     folders the walk never enters
#                           (default: .git node_modules .metadata)
#   FILES_SYNC_CHUNK        remote paths per download call (default: 32)
#   FILES_SYNC_REMOTE_ROOT   Proton Drive root (default: /my-files)
#
# State: ${XDG_STATE_HOME:-~/.local/state}/files-sync/ — lock (flock),
# manifest.tsv (this run's listing, for manual triage), last-run.json
# (outcome ok/partial/failed/skipped, reason, counts, bytes copied,
# lastSuccessAt, finishedAt — read by the Automation Health watchdog),
# and run.log (ET timestamps). Exit status is non-zero when anything
# failed, like backup-manager's upload step, so a partial run is never
# mistaken for success.

files_sync_et() { TZ="America/New_York" date "$@"; }

files_sync_state() { printf '%s' "${FILES_SYNC_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/files-sync}"; }

files_sync_log() {
    local state log
    state="$(files_sync_state)"
    log="$state/run.log"
    mkdir -p "$state"
    printf '[%s] files-sync: %s\n' "$(files_sync_et '+%F %T %z')" "$*" >>"$log"
}

# Internal run counters/lists (globals reset per run).
files_sync_reset() {
    FS_LISTED=0
    FS_PRESENT=0
    FS_COPIED=0
    FS_FAILED=0
    FS_CONFLICTS=0
    FS_DOCS=0
    FS_BYTES=0
    FS_CONFLICT_LIST=()
    FS_FAILED_LIST=()
    FS_DOCS_LIST=()
}

# Write last-run.json. lastSuccessAt advances only on ok/partial — a run
# whose copies landed — and is carried forward otherwise, so the watchdog's
# staleness check keeps tracking while failures stay visible in counts.
files_sync_record() { # outcome reason
    local outcome="$1" reason="${2:-}"
    local state tmp success='null'
    state="$(files_sync_state)"
    if [[ "$outcome" == "ok" || "$outcome" == "partial" ]]; then
        success="\"$(files_sync_et '+%F %T')\""
    else
        local prev_success
        prev_success="$(jq -r '.lastSuccessAt // empty' \
            "$state/last-run.json" 2>/dev/null)" || prev_success=""
        if [[ -n "$prev_success" ]]; then
            success="\"$prev_success\""
        fi
    fi
    tmp="$state/last-run.json.tmp"
    jq -n \
        --argjson success "$success" \
        --arg runDate "$(files_sync_et '+%F')" \
        --arg outcome "$outcome" \
        --arg reason "$reason" \
        --argjson listed "$FS_LISTED" \
        --argjson present "$FS_PRESENT" \
        --argjson copied "$FS_COPIED" \
        --argjson failed "$FS_FAILED" \
        --argjson conflicts "$FS_CONFLICTS" \
        --argjson docs "$FS_DOCS" \
        --argjson bytes "$FS_BYTES" \
        --argjson conflictPaths "$(jq -Rn '$ARGS.positional' --args \
            "${FS_CONFLICT_LIST[@]:0:20}")" \
        --argjson failedFiles "$(jq -Rn '$ARGS.positional' --args \
            "${FS_FAILED_LIST[@]:0:20}")" \
        --argjson docsSkipped "$(jq -Rn '$ARGS.positional' --args \
            "${FS_DOCS_LIST[@]:0:20}")" \
        --arg finishedAt "$(files_sync_et '+%F %T')" \
        '{runDate: $runDate,
            outcome: $outcome,
            reason: (if $reason == "" then null else $reason end),
            counts: {listed: $listed, present: $present, copied: $copied,
                failed: $failed, conflicts: $conflicts, docsSkipped: $docs},
            bytesCopied: $bytes,
            conflicts: $conflictPaths,
            failedFiles: $failedFiles,
            docsSkipped: $docsSkipped,
            lastSuccessAt: $success,
            finishedAt: $finishedAt}' >"$tmp" &&
        mv "$tmp" "$state/last-run.json"
}

# True when any component of a relative path is a name exFAT cannot store:
# it rejects \ : * ? " < > | (and control characters). "/" separates
# components, so each is checked on its own.
files_sync_invalid_name() { # rel-path -> 0 when invalid
    local comp
    local exfat_invalid='[\\:*?"<>|]'
    local IFS=/
    read -ra comps <<<"$1"
    for comp in "${comps[@]}"; do
        if [[ "$comp" =~ $exfat_invalid ]] || [[ "$comp" =~ [[:cntrl:]] ]]; then
            return 0
        fi
    done
    return 1
}

# True when a folder name is excluded from the walk. Defaults skip the
# junk that makes a walk explode: ".git" object stores split into
# hundreds of two-character folders, "node_modules" into one folder per
# package, and Eclipse ".metadata" into per-plugin history folders —
# thousands of Proton API listings per walk for regenerable or
# already-preserved content. Space-separated override in
# ~/.server-extras, applied on the next run without re-provisioning,
# like the other runtime knobs.
files_sync_skip_dir() { # name -> 0 when skipped
    local skip
    # shellcheck disable=SC2086  # space-separated skip list, like the other extras
    for skip in ${FILES_SYNC_SKIP_DIRS:-.git node_modules .metadata}; do
        if [[ "$1" == "$skip" ]]; then
            return 0
        fi
    done
    return 1
}

# The dated-suffix copy target for a conflict: "name (YYYY-MM-DD).ext"
# beside the SSD copy, never overwriting it.
files_sync_conflict_target() { # dest date
    local dir base ext
    dir="$(dirname "$1")"
    base="$(basename "$1")"
    ext=""
    # A dot in the middle splits the extension; leading-dot names have none.
    if [[ "$base" == *.* && "$base" != .* ]]; then
        ext="${base##*.}"
        base="${base%.*}"
    fi
    if [[ -n "$ext" ]]; then
        printf '%s/%s (%s).%s' "$dir" "$base" "$2" "$ext"
    else
        printf '%s/%s (%s)' "$dir" "$base" "$2"
    fi
}

# Escape glob metacharacters so a name is matched literally.
files_sync_glob_escape() { printf '%s' "$1" | sed 's/[][*?\\]/\\&/g'; }

# True when a dated copy of the conflicting remote content already sits
# beside the SSD file (same size): re-download is skipped so a persistent
# conflict does not pile up a new dated copy every week — the conflict
# still counts until one side is resolved by hand. compgen prints one
# match per line, so names with spaces stay whole; newlines in names are
# pathological and unsupported, like the exFAT-invalid names below.
files_sync_has_dated_copy() { # dest size
    local dir base ext pat cand
    dir="$(dirname "$1")"
    base="$(basename "$1")"
    ext=""
    if [[ "$base" == *.* && "$base" != .* ]]; then
        ext="${base##*.}"
        base="${base%.*}"
    fi
    if [[ -n "$ext" ]]; then
        pat="$(files_sync_glob_escape "$base") (*).$(files_sync_glob_escape "$ext")"
    else
        pat="$(files_sync_glob_escape "$base") (*)"
    fi
    while IFS= read -r cand; do
        [[ -n "$cand" ]] || continue
        [[ -f "$cand" ]] || continue
        if [[ "$(stat -c %s "$cand" 2>/dev/null)" == "$2" ]]; then
            return 0
        fi
    done < <(compgen -G "$dir/$pat")
    return 1
}

# files_sync [--dry-run]: one sync pass. Returns 0 on a clean (or skipped
# or dry) run, non-zero when anything failed.
files_sync() {
    local dry=0 arg bin mount dest_root folders chunk remote_root state
    for arg in "$@"; do
        case "$arg" in
        --dry-run) dry=1 ;;
        -h | --help)
            sed -n '3,50p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            return 0
            ;;
        *)
            printf 'files-sync: unknown option: %s\n' "$arg" >&2
            return 2
            ;;
        esac
    done

    state="$(files_sync_state)"
    mkdir -p "$state"
    files_sync_reset
    export PROTON_DRIVE_CREDENTIALS_STORE="${PROTON_DRIVE_CREDENTIALS_STORE:-unsafe_file}"
    bin="${FILES_SYNC_BIN:-proton-drive}"
    mount="${FILES_SYNC_MOUNT:-/media/$(id -un)/T7 Shield}"
    dest_root="${FILES_SYNC_DEST_ROOT:-$mount/Garret}"
    # shellcheck disable=SC2206  # space-separated folder list, like the other extras
    folders=(${FILES_SYNC_FOLDERS:-Books Documents})
    chunk="${FILES_SYNC_CHUNK:-32}"
    if [[ ! "$chunk" =~ ^[0-9]+$ ]] || ((chunk < 1)); then
        chunk=32
    fi
    remote_root="${FILES_SYNC_REMOTE_ROOT:-/my-files}"

    if ((dry == 0)); then
        files_sync_log "run starting ($*)"
    fi

    # One run at a time: a missed lock holder means a run is still in
    # flight, not an error worth failing the unit over.
    exec 9>"$state/lock"
    if ! flock -n 9; then
        printf 'files-sync: another run holds the lock; skipping.\n'
        if ((dry == 0)); then
            files_sync_record "skipped" "lock-held"
        fi
        return 0
    fi

    if ! command -v jq >/dev/null 2>&1; then
        files_sync_log 'ERROR: jq is required'
        if ((dry == 0)); then
            files_sync_record "failed" "jq-missing"
        fi
        return 1
    fi

    # The T7 is only mounted by the Sunday backup cron; this job mounts it
    # itself through the idempotent helper before touching anything. But a
    # stale positive dentry can make a lost exFAT entry look present to
    # stat() for as long as the mount persists (observed on the server:
    # two first-run copies vanished at the next remount) — so a mounted
    # drive is unmounted first, best-effort, and every run classifies
    # against a freshly mounted view.
    if findmnt -rn -o TARGET "$mount" >/dev/null 2>&1; then
        if sudo -n umount "$mount" 2>/dev/null; then
            files_sync_log "remounting the drive for a truthful on-disk view"
        else
            files_sync_log "drive busy; classifying against the current mount"
        fi
    fi
    if ! findmnt -rn -o TARGET "$mount" >/dev/null 2>&1; then
        local ensure="$HOME/.local/bin/ensure-t7-shield-mounted.sh"
        if [[ -x "$ensure" ]]; then
            files_sync_log "drive not mounted; running the mount helper"
            "$ensure" || true
        fi
        if ! findmnt -rn -o TARGET "$mount" >/dev/null 2>&1; then
            files_sync_log "ERROR: $mount is not mounted; drive attached?"
            if ((dry == 0)); then
                files_sync_record "failed" "t7-not-mounted"
            fi
            return 1
        fi
    fi
    if ! mkdir -p "$dest_root"; then
        files_sync_log "ERROR: cannot create $dest_root"
        if ((dry == 0)); then
            files_sync_record "failed" "t7-not-mounted"
        fi
        return 1
    fi

    # A cheap root listing doubles as the session check: an expired sign-in
    # fails here, before any walk, with a reason the watchdog can name.
    if ! command -v "$bin" >/dev/null 2>&1; then
        files_sync_log "ERROR: $bin not found on PATH"
        if ((dry == 0)); then
            files_sync_record "failed" "cli-missing"
        fi
        return 1
    fi
    local probe_err probe
    probe_err="$(mktemp "${TEMP_DIR:-/tmp}/files-sync-err.XXXXXX")"
    if ! probe="$("$bin" filesystem list "$remote_root" --json 2>"$probe_err")" ||
        ! jq -e 'type == "array"' <<<"$probe" >/dev/null 2>&1; then
        local reason="probe-failed"
        if grep -qiE 'login|auth|credential|session' "$probe_err"; then
            reason="auth-expired"
        fi
        files_sync_log "ERROR: Proton Drive probe failed ($reason): $(head -c 300 "$probe_err")"
        rm -f "$probe_err"
        if ((dry == 0)); then
            files_sync_record "failed" "$reason"
        fi
        return 1
    fi
    rm -f "$probe_err"

    # Recursive walk: the CLI lists one level per call, so folders queue.
    # "/" in a node name is escaped with a backslash in remote paths, per
    # the CLI's path rules — though such names are rejected as exFAT-invalid
    # below anyway.
    local -a manifest=() queue=()
    local folder item remote prel listing entry type name size media
    for folder in "${folders[@]}"; do
        queue=("$remote_root/$folder|$folder")
        while ((${#queue[@]} > 0)); do
            item="${queue[0]}"
            queue=("${queue[@]:1}")
            remote="${item%%|*}"
            prel="${item#*|}"
            if [[ -z "$remote" ]]; then
                # Unreachable barring a path-construction bug; guarded so
                # it can never spin or hit the account root.
                FS_FAILED=$((FS_FAILED + 1))
                FS_FAILED_LIST+=("$prel|list-failed")
                files_sync_log "ERROR: refusing to list an empty remote path for $prel"
                continue
            fi
            if ! listing="$("$bin" filesystem list "$remote" --json 2>>"$probe_err")" ||
                ! jq -e 'type == "array"' <<<"$listing" >/dev/null 2>&1; then
                FS_FAILED=$((FS_FAILED + 1))
                FS_FAILED_LIST+=("$prel|list-failed")
                files_sync_log "ERROR: listing failed for $remote: $(head -c 300 "$probe_err" | tail -c 200)"
                : >"$probe_err"
                continue
            fi
            while IFS= read -r entry; do
                type="$(jq -r '.type // empty' <<<"$entry")"
                name="$(jq -r 'if (.name.ok // false) then (.name.value // empty) else empty end' \
                    <<<"$entry")"
                if [[ -z "$name" ]]; then
                    # Undecryptable names can only be addressed by UID;
                    # counting them as failed keeps them visible.
                    FS_FAILED=$((FS_FAILED + 1))
                    FS_FAILED_LIST+=("$prel|name-undecryptable")
                    continue
                fi
                case "$type" in
                folder)
                    if files_sync_skip_dir "$name"; then
                        continue
                    fi
                    queue+=("$remote/${name//\//\\\/}|$prel/$name")
                    ;;
                file)
                    # Proton Docs and Sheets carry a proton-native media
                    # type and cannot be exported by the CLI: counting
                    # them here keeps a Sheet from failing every run
                    # while keeping it visible in the report.
                    media="$(jq -r '.mediaType // empty' <<<"$entry")"
                    if [[ "$media" == application/vnd.proton.* ]]; then
                        FS_DOCS=$((FS_DOCS + 1))
                        FS_DOCS_LIST+=("$prel/$name")
                        continue
                    fi
                    # claimedSize is the plaintext size the download
                    # produces (storageSize includes encryption padding).
                    size="$(jq -r '.activeRevision.claimedSize // 0' <<<"$entry")"
                    manifest+=("$prel/$name"$'\t'"$size"$'\t'"$remote/${name//\//\\\/}")
                    ;;
                esac
            done < <(jq -c '.[]' <<<"$listing")
        done
    done
    rm -f "$probe_err"
    # The manifest is a run artifact for manual triage, not watchdog state:
    # a dry run writes nothing (and an empty walk writes an empty file).
    if ((dry == 0)); then
        if ((${#manifest[@]} > 0)); then
            printf '%s\n' "${manifest[@]}" >"$state/manifest.tsv"
        else
            : >"$state/manifest.tsv"
        fi
    fi

    # Classify every manifest entry against the SSD.
    local line rel dest local_size target
    local -a dl_rel=() dl_size=() dl_remote=() dl_dir=() dl_target=()
    for line in "${manifest[@]}"; do
        IFS=$'\t' read -r rel size remote <<<"$line"
        FS_LISTED=$((FS_LISTED + 1))
        dest="$dest_root/$rel"
        # exFAT rejects these characters in names (and "/" is a path
        # separator everywhere); such files cannot be stored as-is.
        if files_sync_invalid_name "$rel"; then
            FS_FAILED=$((FS_FAILED + 1))
            FS_FAILED_LIST+=("$rel|invalid-name")
            continue
        fi
        if [[ -e "$dest" && ! -f "$dest" ]]; then
            FS_FAILED=$((FS_FAILED + 1))
            FS_FAILED_LIST+=("$rel|dest-blocked")
            continue
        fi
        if [[ -f "$dest" ]]; then
            local_size="$(stat -c %s "$dest" 2>/dev/null || echo -1)"
            if [[ "$local_size" == "$size" ]]; then
                FS_PRESENT=$((FS_PRESENT + 1))
                continue
            fi
            # Never overwrite: a dated copy of the Proton version belongs
            # beside the SSD copy, flagged as a conflict.
            FS_CONFLICTS=$((FS_CONFLICTS + 1))
            FS_CONFLICT_LIST+=("$rel")
            if ! files_sync_has_dated_copy "$dest" "$size"; then
                target="$(files_sync_conflict_target "$dest" "$(files_sync_et '+%F')")"
                dl_rel+=("$rel")
                dl_size+=("$size")
                dl_remote+=("$remote")
                dl_dir+=("$(dirname "$dest")")
                dl_target+=("$target")
            fi
        else
            dl_rel+=("$rel")
            dl_size+=("$size")
            dl_remote+=("$remote")
            dl_dir+=("$(dirname "$dest")")
            dl_target+=("$dest")
        fi
    done

    local pending=0 idx
    for idx in "${!dl_size[@]}"; do
        pending=$((pending + dl_size[idx]))
    done
    if ((pending > 0)); then
        local avail
        avail="$(df -B1 --output=avail "$dest_root" 2>/dev/null | tail -1)" || avail=0
        if ((pending > avail)); then
            files_sync_log "ERROR: $pending bytes pending exceeds $avail free on $dest_root"
            if ((dry == 0)); then
                files_sync_record "failed" "no-space"
            fi
            return 1
        fi
    fi

    if ((dry == 1)); then
        printf 'files-sync (dry run): %s listed, %s present, %s to copy (%s bytes), %s conflict(s), %s failed\n' \
            "$FS_LISTED" "$FS_PRESENT" "${#dl_rel[@]}" "$pending" "$FS_CONFLICTS" "$FS_FAILED"
        local shown=0
        for idx in "${!dl_rel[@]}"; do
            ((shown >= 20)) && break
            printf '  copy %s (%s bytes)\n' "${dl_rel[idx]}" "${dl_size[idx]}"
            shown=$((shown + 1))
        done
        return 0
    fi

    # Chunked downloads through a staging dir on the SSD itself: same
    # filesystem, so a verified file renames into place atomically and a
    # large backlog never touches the system disk.
    local staging="$dest_root/.files-sync-staging"
    local -A groups=()
    for idx in "${!dl_rel[@]}"; do
        groups["${dl_dir[idx]}"]+="$idx "
    done
    local dir idxs start i paths staged actual mv_err
    rm -rf "$staging"
    mkdir -p "$staging"
    for dir in "${!groups[@]}"; do
        # shellcheck disable=SC2206  # idxs are generated space-separated above
        idxs=(${groups[$dir]})
        for ((start = 0; start < ${#idxs[@]}; start += chunk)); do
            paths=()
            for ((i = start; i < start + chunk && i < ${#idxs[@]}; i++)); do
                paths+=("${dl_remote[idxs[i]]}")
            done
            rm -rf "${staging:?}"/* "${staging:?}"/.[!.]* "${staging:?}"/..?* 2>/dev/null || true
            if ! "$bin" filesystem download "${paths[@]}" "$staging" \
                >>"$state/download.log" 2>&1; then
                for ((i = start; i < start + chunk && i < ${#idxs[@]}; i++)); do
                    FS_FAILED=$((FS_FAILED + 1))
                    FS_FAILED_LIST+=("${dl_rel[idxs[i]]}|download-failed")
                done
                files_sync_log "ERROR: download chunk failed in $dir (${#paths[@]} file(s))"
                continue
            fi
            mkdir -p "$dir" 2>/dev/null || true
            for ((i = start; i < start + chunk && i < ${#idxs[@]}; i++)); do
                idx="${idxs[i]}"
                staged="$staging/$(basename "${dl_rel[idx]}")"
                if [[ ! -f "$staged" ]]; then
                    # The CLI silently skips Proton Docs/Sheets: a file it
                    # declines to download lands here, not in a mv error.
                    FS_FAILED=$((FS_FAILED + 1))
                    FS_FAILED_LIST+=("${dl_rel[idx]}|download-missing")
                    continue
                fi
                actual="$(stat -c %s "$staged" 2>/dev/null || echo -1)"
                if [[ "$actual" != "${dl_size[idx]}" ]]; then
                    FS_FAILED=$((FS_FAILED + 1))
                    FS_FAILED_LIST+=("${dl_rel[idx]}|size-mismatch")
                    rm -f "$staged"
                    continue
                fi
                if mv_err="$(mv -f -- "$staged" "${dl_target[idx]}" 2>&1)"; then
                    FS_COPIED=$((FS_COPIED + 1))
                    FS_BYTES=$((FS_BYTES + dl_size[idx]))
                else
                    FS_FAILED=$((FS_FAILED + 1))
                    FS_FAILED_LIST+=("${dl_rel[idx]}|move-failed")
                    files_sync_log "ERROR: move failed for ${dl_rel[idx]}: $mv_err"
                fi
            done
        done
    done
    rm -rf "$staging"

    # A run with failures but also progress is partial; failures with no
    # copies landed is failed. Conflicts never fail the run — the sync
    # itself worked; the watchdog surfaces them as a warning.
    local outcome="ok"
    if ((FS_FAILED > 0)); then
        if ((FS_COPIED > 0)); then
            outcome="partial"
        else
            outcome="failed"
        fi
    fi
    files_sync_record "$outcome" ""
    files_sync_log "run finished (outcome $outcome; listed $FS_LISTED, present $FS_PRESENT, copied $FS_COPIED, failed $FS_FAILED, conflicts $FS_CONFLICTS)"
    printf 'files-sync: %s (%s copied, %s failed, %s conflicts)\n' \
        "$outcome" "$FS_COPIED" "$FS_FAILED" "$FS_CONFLICTS"
    if [[ "$outcome" == "ok" ]]; then
        return 0
    fi
    return 1
}
