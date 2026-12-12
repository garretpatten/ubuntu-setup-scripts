#!/usr/bin/env bats
# Unit tests for src/scripts/lib/files-sync.sh (weekly Proton Drive → T7
# Shield copy job): staging-then-rename downloads, size comparison,
# conflict handling, never-deletes, chunking, failure reason codes, the
# lock, and the dry-run no-write contract. The proton-drive CLI is a
# fixture-tree stub; findmnt and df are stubbed per sandbox.
# shellcheck disable=SC2030,SC2031,SC2329

setup() {
    load ../helpers/setup
    common_setup
    # shellcheck source=../../src/scripts/lib/files-sync.sh
    source "$REAL_SCRIPTS_DIR/lib/files-sync.sh"

    export XDG_STATE_HOME="$SANDBOX/state"
    export FILES_SYNC_STATE="$XDG_STATE_HOME/files-sync"
    export PROTON_STUB_REMOTE="$SANDBOX/remote"
    export FILES_SYNC_BIN="$SANDBOX/bin/proton-drive"
    export FILES_SYNC_MOUNT="$SANDBOX/mnt/T7 Shield"
    export FILES_SYNC_DEST_ROOT="$FILES_SYNC_MOUNT/Garret"
    unset FILES_SYNC_FOLDERS FILES_SYNC_CHUNK PROTON_STUB_AUTH_FAIL \
        FINDMNT_STUB_FAIL DF_STUB_AVAIL

    # Local stubs: the CLI serves a fixture tree; findmnt reports the
    # mount as live exactly when its directory exists; df reports a
    # healthy free-space figure unless the test overrides it.
    mkdir -p "$SANDBOX/bin"
    cat >"$SANDBOX/bin/proton-drive" <<'STUB'
#!/bin/bash
# proton-drive stub: serves the fixture tree at $PROTON_STUB_REMOTE as
# /my-files. list prints one JSON level; download copies fixture files
# into the local folder, with per-name fault injection for failure cases.
printf 'proton-drive %s\n' "$*" >>"${STUB_CALL_LOG:-/dev/null}"
if [[ "${PROTON_STUB_AUTH_FAIL:-}" == "1" ]]; then
    echo "You need to login first" >&2
    exit 1
fi
sub="$2"
case "$sub" in
    list)
        path="$3"
        dir="$PROTON_STUB_REMOTE${path#/my-files}"
        if [[ ! -d "$dir" ]]; then
            echo "path not found: $path" >&2
            exit 1
        fi
        first=1
        printf '['
        while IFS= read -r -d '' f; do
            name="$(basename "$f")"
            if [[ -d "$f" ]]; then
                entry="$(jq -cn --arg n "$name" \
                    '{name: {ok: true, value: $n}, type: "folder"}')"
            else
                size="$(stat -c %s "$f")"
                entry="$(jq -cn --arg n "$name" --argjson s "$size" \
                    '{name: {ok: true, value: $n}, type: "file",
                        activeRevision: {claimedSize: $s}}')"
                case "$name" in
                *PROTONDOC*)
                    entry="$(jq -c --arg m 'application/vnd.proton.sheet' \
                        '.mediaType = $m' <<<"$entry")"
                    ;;
                esac
            fi
            [[ -n "$first" ]] || printf ','
            first=
            printf '%s' "$entry"
        done < <(find "$dir" -mindepth 1 -maxdepth 1 -print0 | sort -z)
        printf ']\n'
        ;;
    download)
        dest="${!#}"
        for remote in "${@:3:$#-3}"; do
            src="$PROTON_STUB_REMOTE${remote#/my-files}"
            name="$(basename "$src")"
            case "$name" in
                *FAILME*)
                    echo "download failed for $name" >&2
                    exit 1
                    ;;
                *SIZEMISS*)
                    # Corrupt copy: wrong size after download.
                    head -c 1 "$src" >"$dest/$name"
                    ;;
                *DOCSONLY*)
                    # The CLI skips Proton Docs: nothing lands at all.
                    ;;
                *)
                    cp "$src" "$dest/$name"
                    ;;
            esac
        done
        echo "Transfer summary: downloaded"
        ;;
    *)
        echo "unexpected command: $*" >&2
        exit 1
        ;;
esac
STUB
    cat >"$SANDBOX/bin/findmnt" <<'STUB'
#!/bin/bash
# findmnt stub: the target counts as mounted when its directory exists.
if [[ "${FINDMNT_STUB_FAIL:-}" == "1" ]]; then
    exit 1
fi
target="${!#}"
if [[ -d "$target" ]]; then
    echo "$target"
    exit 0
fi
exit 1
STUB
    cat >"$SANDBOX/bin/df" <<'STUB'
#!/bin/bash
# df stub: reports a large free figure unless the test overrides it.
printf 'Avail\n%s\n' "${DF_STUB_AVAIL:-999999999999}"
STUB
    chmod +x "$SANDBOX/bin"/*
    export PATH="$SANDBOX/bin:$PATH"

    # The mounted drive and the remote fixture root. The default folder
    # pair (Books, Documents) must both exist so a listing failure never
    # leaks into unrelated assertions.
    mkdir -p "$FILES_SYNC_MOUNT" "$PROTON_STUB_REMOTE/Books" \
        "$PROTON_STUB_REMOTE/Documents"
    # The default folder pair, Books and Documents, is exercised below.
    mkfile() { # relative-under-remote size
        mkdir -p "$PROTON_STUB_REMOTE/$(dirname "$1")"
        head -c "$2" /dev/zero >"$PROTON_STUB_REMOTE/$1"
    }
}

teardown() {
    common_teardown
}

@test "missing files download through staging and land verified" {
    mkfile "Books/a.bin" 100
    mkfile "Books/b.bin" 200
    run files_sync
    assert_success
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Books/a.bin"
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Books/b.bin"
    [[ "$(stat -c %s "$FILES_SYNC_DEST_ROOT/Books/a.bin")" == "100" ]]
    [[ "$(stat -c %s "$FILES_SYNC_DEST_ROOT/Books/b.bin")" == "200" ]]
    # Staging is cleaned up after the run.
    assert_not_exists "$FILES_SYNC_DEST_ROOT/.files-sync-staging"
    assert_equal "ok" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "2" "$(jq -r .counts.copied "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "2" "$(jq -r .counts.listed "$FILES_SYNC_STATE/last-run.json")"
    jq -e '.lastSuccessAt != null' "$FILES_SYNC_STATE/last-run.json"
    # The manifest keeps this run's listing for manual triage.
    assert_file_exists "$FILES_SYNC_STATE/manifest.tsv"
}

@test "present files are skipped and never re-downloaded" {
    mkfile "Books/a.bin" 100
    mkdir -p "$FILES_SYNC_DEST_ROOT/Books"
    head -c 100 /dev/zero >"$FILES_SYNC_DEST_ROOT/Books/a.bin"
    run files_sync
    assert_success
    assert_equal "1" "$(jq -r .counts.present "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "0" "$(jq -r .counts.copied "$FILES_SYNC_STATE/last-run.json")"
    refute_stub_call '^proton-drive filesystem download'
}

@test "size conflicts never overwrite; the Proton version lands beside with a dated suffix" {
    mkfile "Books/a.bin" 100
    mkdir -p "$FILES_SYNC_DEST_ROOT/Books"
    head -c 999 /dev/zero >"$FILES_SYNC_DEST_ROOT/Books/a.bin"
    run files_sync
    assert_success
    # The SSD copy is untouched.
    [[ "$(stat -c %s "$FILES_SYNC_DEST_ROOT/Books/a.bin")" == "999" ]]
    # The Proton version sits beside it with today's date suffix.
    dated="$(printf '%s/a (%s).bin' "$FILES_SYNC_DEST_ROOT/Books" \
        "$(TZ=America/New_York date '+%F')")"
    assert_file_exists "$dated"
    [[ "$(stat -c %s "$dated")" == "100" ]]
    assert_equal "1" "$(jq -r .counts.conflicts "$FILES_SYNC_STATE/last-run.json")"
    # A same-day re-run does not pile up another dated copy.
    run files_sync
    assert_success
    assert_equal "1" "$(jq -r .counts.conflicts "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "0" "$(jq -r .counts.copied "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "1" "$(find "$FILES_SYNC_DEST_ROOT/Books" -name 'a (*).bin' | wc -l)"
}

@test "subfolders walk recursively into matching SSD subfolders" {
    mkfile "Documents/Receipts/r1.bin" 50
    mkfile "Documents/Taxes/2025/t.bin" 10
    run files_sync
    assert_success
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Documents/Receipts/r1.bin"
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Documents/Taxes/2025/t.bin"
    assert_equal "2" "$(jq -r .counts.copied "$FILES_SYNC_STATE/last-run.json")"
}

@test "never deletes: files unknown to Proton stay on the SSD" {
    mkdir -p "$FILES_SYNC_DEST_ROOT/Books"
    head -c 42 /dev/zero >"$FILES_SYNC_DEST_ROOT/Books/local-only.bin"
    mkfile "Books/a.bin" 100
    run files_sync
    assert_success
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Books/local-only.bin"
    [[ "$(stat -c %s "$FILES_SYNC_DEST_ROOT/Books/local-only.bin")" == "42" ]]
}

@test "a failed download chunk marks the run partial; other folders still copy" {
    mkfile "Books/a.bin" 100
    mkfile "Documents/FAILME.bin" 80
    run files_sync
    assert_failure
    assert_equal "partial" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "1" "$(jq -r .counts.copied "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "1" "$(jq -r .counts.failed "$FILES_SYNC_STATE/last-run.json")"
    jq -e '.failedFiles[0] == "Documents/FAILME.bin|download-failed"' \
        "$FILES_SYNC_STATE/last-run.json"
}

@test "a size-mismatched staged copy is discarded and counted failed" {
    mkfile "Books/a.bin" 100
    mkfile "Documents/SIZEMISS.bin" 80
    run files_sync
    assert_failure
    assert_equal "partial" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    jq -e '.failedFiles[0] == "Documents/SIZEMISS.bin|size-mismatch"' \
        "$FILES_SYNC_STATE/last-run.json"
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Documents/SIZEMISS.bin"
}

@test "a file the CLI declines to download (Proton Docs) counts as download-missing" {
    mkfile "Books/DOCSONLY.bin" 60
    run files_sync
    assert_failure
    assert_equal "failed" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    jq -e '.failedFiles[0] == "Books/DOCSONLY.bin|download-missing"' \
        "$FILES_SYNC_STATE/last-run.json"
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Books/DOCSONLY.bin"
}

@test "an auth failure records auth-expired before any walk" {
    export PROTON_STUB_AUTH_FAIL=1
    run files_sync
    assert_failure
    assert_equal "failed" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "auth-expired" "$(jq -r .reason "$FILES_SYNC_STATE/last-run.json")"
    jq -e '.lastSuccessAt == null' "$FILES_SYNC_STATE/last-run.json"
    refute_stub_call '^proton-drive filesystem list /my-files/Books'
}

@test "an unmounted drive with no helper records t7-not-mounted" {
    export FINDMNT_STUB_FAIL=1
    run files_sync
    assert_failure
    assert_equal "failed" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "t7-not-mounted" "$(jq -r .reason "$FILES_SYNC_STATE/last-run.json")"
}

@test "the mount helper runs and the sync proceeds" {
    rm -rf "$FILES_SYNC_MOUNT"
    mkdir -p "$HOME/.local/bin"
    cat >"$HOME/.local/bin/ensure-t7-shield-mounted.sh" <<'EOF'
#!/bin/bash
printf 'ensure-t7-shield-mounted.sh\n' >>"${STUB_CALL_LOG:-/dev/null}"
mkdir -p "$FILES_SYNC_MOUNT"
EOF
    chmod +x "$HOME/.local/bin/ensure-t7-shield-mounted.sh"
    mkfile "Books/a.bin" 100
    run files_sync
    assert_success
    assert_stub_call '^ensure-t7-shield-mounted\.sh$'
    assert_equal "1" "$(jq -r .counts.copied "$FILES_SYNC_STATE/last-run.json")"
}

@test "a mounted drive is remounted before classification" {
    mkfile "Books/a.bin" 100
    run files_sync
    assert_success
    # Best-effort fresh mount: the exFAT driver can serve a lost entry
    # through a stale dcache entry for as long as the mount persists.
    assert_stub_call '^sudo -n umount '
    assert_equal "1" "$(jq -r .counts.copied "$FILES_SYNC_STATE/last-run.json")"
}

@test "a free-space shortfall records no-space and downloads nothing" {
    mkfile "Books/big.bin" 100
    export DF_STUB_AVAIL=10
    run files_sync
    assert_failure
    assert_equal "failed" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "no-space" "$(jq -r .reason "$FILES_SYNC_STATE/last-run.json")"
    refute_stub_call '^proton-drive filesystem download'
}

@test "a held lock records skipped without failing" {
    mkdir -p "$FILES_SYNC_STATE"
    (
        exec 9>"$FILES_SYNC_STATE/lock"
        flock 9
        sleep 5
    ) &
    holder=$!
    run files_sync
    assert_success
    assert_equal "skipped" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "lock-held" "$(jq -r .reason "$FILES_SYNC_STATE/last-run.json")"
    refute_stub_call '^proton-drive filesystem list'
    kill "$holder" 2>/dev/null || true
}

@test "dry-run lists what would copy and writes no state" {
    mkfile "Books/a.bin" 100
    run files_sync --dry-run
    assert_success
    assert_output --partial 'dry run'
    assert_output --partial 'Books/a.bin'
    refute_stub_call '^proton-drive filesystem download'
    assert_not_exists "$FILES_SYNC_STATE/last-run.json"
    assert_not_exists "$FILES_SYNC_STATE/manifest.tsv"
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Books/a.bin"
}

@test "exFAT-invalid names are rejected as failed, not downloaded" {
    mkfile "Books/bad:name.bin" 100
    run files_sync
    assert_failure
    assert_equal "failed" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
    jq -e '.failedFiles[0] == "Books/bad:name.bin|invalid-name"' \
        "$FILES_SYNC_STATE/last-run.json"
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Books/bad:name.bin"
    refute_stub_call '^proton-drive filesystem download'
}

@test "the folder list comes from FILES_SYNC_FOLDERS" {
    export FILES_SYNC_FOLDERS="Pics"
    mkfile "Pics/one.bin" 10
    mkfile "Books/ignored.bin" 10
    run files_sync
    assert_success
    assert_equal "1" "$(jq -r .counts.listed "$FILES_SYNC_STATE/last-run.json")"
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Pics/one.bin"
    refute_stub_call '^proton-drive filesystem list /my-files/Books'
}

@test ".git folders are skipped from the walk by default" {
    mkfile "Books/repo/.git/config" 50
    mkfile "Books/repo/src/a.bin" 100
    run files_sync
    assert_success
    # The repo's real content copies; .git is never listed or copied.
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Books/repo/src/a.bin"
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Books/repo/.git"
    refute_stub_call '^proton-drive filesystem list /my-files/Books/repo/\.git'
    assert_equal "1" "$(jq -r .counts.listed "$FILES_SYNC_STATE/last-run.json")"
}

@test "node_modules and .metadata are skipped by default too" {
    mkfile "Books/app/node_modules/pkg/index.bin" 10
    mkfile "Books/proj/.metadata/.plugins/1/hist.bin" 10
    mkfile "Books/keep/a.bin" 10
    run files_sync
    assert_success
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Books/keep/a.bin"
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Books/app/node_modules"
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Books/proj/.metadata"
    refute_stub_call 'node_modules'
    refute_stub_call '\.metadata'
    assert_equal "1" "$(jq -r .counts.listed "$FILES_SYNC_STATE/last-run.json")"
}

@test "FILES_SYNC_SKIP_DIRS replaces the default skip list" {
    export FILES_SYNC_SKIP_DIRS="skipme"
    mkfile "Books/keep/a.bin" 10
    mkfile "Books/skipme/b.bin" 10
    mkfile "Books/.git/config" 10
    run files_sync
    assert_success
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Books/keep/a.bin"
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Books/skipme"
    # With the default replaced, .git is an ordinary folder again.
    assert_file_exists "$FILES_SYNC_DEST_ROOT/Books/.git/config"
}

@test "Proton Docs and Sheets are counted, not failed" {
    mkfile "Books/portfolio PROTONDOC" 100
    mkfile "Books/real.bin" 100
    run files_sync
    assert_success
    assert_equal "1" "$(jq -r .counts.docsSkipped "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "1" "$(jq -r .counts.copied "$FILES_SYNC_STATE/last-run.json")"
    assert_equal "0" "$(jq -r .counts.failed "$FILES_SYNC_STATE/last-run.json")"
    jq -e '.docsSkipped[0] == "Books/portfolio PROTONDOC"' \
        "$FILES_SYNC_STATE/last-run.json"
    # A Doc never lands on the SSD and never blocks the run.
    assert_not_exists "$FILES_SYNC_DEST_ROOT/Books/portfolio PROTONDOC"
    assert_equal "ok" "$(jq -r .outcome "$FILES_SYNC_STATE/last-run.json")"
}

@test "FILES_SYNC_CHUNK bounds the remote paths per download call" {
    export FILES_SYNC_CHUNK=1
    mkfile "Books/a.bin" 10
    mkfile "Books/b.bin" 20
    mkfile "Books/c.bin" 30
    run files_sync
    assert_success
    assert_equal "3" "$(grep -c '^proton-drive filesystem download' "$STUB_CALL_LOG")"
}
