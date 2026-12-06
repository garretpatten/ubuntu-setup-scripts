#!/usr/bin/env bats
# Unit tests for src/scripts/lib/dotfiles-sync.sh (issue #108 job
# semantics: clean clone applies and relinks; dirty / local-commits /
# non-fast-forward clones skip + notify with exit 0).

setup() {
    load ../helpers/setup
    common_setup
    # The parent shell may leak sync-policy variables (e.g. an exported
    # DOTFILES_SYNC_NOTIFY=0 from ~/.local_extras) that would suppress the
    # notification under test; the sandbox tests a fresh machine's
    # defaults. The same applies to clone-location overrides.
    unset DOTFILES_SYNC_NOTIFY DOTFILES_HOME DOTFILES_REPO
    # shellcheck source=../../src/scripts/lib/download.sh
    source "$REAL_SCRIPTS_DIR/lib/download.sh"
    # shellcheck source=../../src/scripts/lib/dotfiles-install.sh
    source "$REAL_SCRIPTS_DIR/lib/dotfiles-install.sh"
    # shellcheck source=../../src/scripts/lib/dotfiles-sync.sh
    source "$REAL_SCRIPTS_DIR/lib/dotfiles-sync.sh"

    # Model the real machine: a working clone at ~/Projects/dotfiles with
    # a local origin (no network), seeded from the dotfiles fixtures.
    ORIGIN="$SANDBOX/dotfiles-origin"
    cp -a "$FIXTURES_DIR/dotfiles" "$ORIGIN"
    git -C "$ORIGIN" init -q
    git -C "$ORIGIN" add -A
    git -C "$ORIGIN" commit -q -m "fixture"
    git clone -q "$ORIGIN" "$HOME/Projects/dotfiles"

    export XDG_CONFIG_HOME="$HOME/.config"
    export XDG_STATE_HOME="$SANDBOX/state"
    LOG_FILE="$XDG_STATE_HOME/dotfiles-sync.log"

    # Local fakes for the job's guarded commands (nvim, notify-send) so
    # runs record into the stub log; kept out of tests/stubs because a
    # shared nvim stub would satisfy the neovim installer's PATH guard.
    # The stub bodies keep their own quoting, so the formats stay literal.
    mkdir -p "$SANDBOX/bin"
    # shellcheck disable=SC2016
    printf '#!/bin/bash\necho "nvim $*" >>"${STUB_CALL_LOG:-/dev/null}"\nexit 0\n' >"$SANDBOX/bin/nvim"
    # shellcheck disable=SC2016
    printf '#!/bin/bash\necho "notify-send $*" >>"${STUB_CALL_LOG:-/dev/null}"\nexit 0\n' >"$SANDBOX/bin/notify-send"
    chmod +x "$SANDBOX/bin/nvim" "$SANDBOX/bin/notify-send"
    export PATH="$SANDBOX/bin:$PATH"

    # Local-only manifest entries (no url downloads in these tests).
    MANIFEST="$SANDBOX/manifest"
    {
        echo "file git/gitconfig ~/.gitconfig"
        echo "link shell/zshrc ~/.zshrc"
    } >"$MANIFEST"
}

teardown() {
    common_teardown
}

@test "clean clone fast-forwards, relinks new apps, restores plugins, stays quiet" {
    # The origin grows a new app config dir plus a tracked-file change.
    mkdir -p "$ORIGIN/config/newapp"
    printf 'new\n' >"$ORIGIN/config/newapp/newapp.conf"
    printf 'updated\n' >"$ORIGIN/git/gitconfig"
    git -C "$ORIGIN" add -A
    git -C "$ORIGIN" commit -q -m "newapp"

    run dotfiles_sync "$MANIFEST"
    assert_success
    # The pull fast-forwarded the clone to the origin.
    assert_equal \
        "$(git -C "$HOME/Projects/dotfiles" rev-parse HEAD)" \
        "$(git -C "$ORIGIN" rev-parse HEAD)"
    # The relink pass picked up the newly added app dir.
    assert_link_exists "$XDG_CONFIG_HOME/newapp"
    assert_link_exists "$XDG_CONFIG_HOME/btop"
    # Manifest entries applied.
    assert_link_exists "$HOME/.zshrc"
    assert_file_exists "$HOME/.gitconfig"
    # Plugins restored from the repo's lazy-lock.json pins.
    assert_stub_call '^nvim --headless \+Lazy! restore \+qa$'
    # A healthy run never notifies.
    refute_stub_call 'notify-send'
    # The run logged to the state log.
    assert_file_exists "$LOG_FILE"
    assert_file_contains "$LOG_FILE" 'done'
}

@test "dirty clone skips with a notification and exits 0" {
    local clone_head
    clone_head="$(git -C "$HOME/Projects/dotfiles" rev-parse HEAD)"
    printf 'junk\n' >>"$HOME/Projects/dotfiles/git/gitconfig"
    # The origin moves ahead to prove the pull is never attempted.
    mkdir -p "$ORIGIN/config/newapp"
    printf 'new\n' >"$ORIGIN/config/newapp/newapp.conf"
    git -C "$ORIGIN" add -A
    git -C "$ORIGIN" commit -q -m "newapp"

    run dotfiles_sync "$MANIFEST"
    assert_success
    assert_stub_call '^notify-send -u low dotfiles sync skipped'
    assert_file_contains "$LOG_FILE" 'skip'
    # Local state untouched: HEAD unchanged, no relink of the new app.
    assert_equal "$(git -C "$HOME/Projects/dotfiles" rev-parse HEAD)" "$clone_head"
    assert_file_not_exists "$XDG_CONFIG_HOME/newapp"
}

@test "clone with local commits skips with a notification and exits 0" {
    local clone_head
    printf 'local\n' >"$HOME/Projects/dotfiles/LOCAL"
    git -C "$HOME/Projects/dotfiles" add LOCAL
    git -C "$HOME/Projects/dotfiles" commit -q -m "local"
    clone_head="$(git -C "$HOME/Projects/dotfiles" rev-parse HEAD)"

    run dotfiles_sync "$MANIFEST"
    assert_success
    assert_stub_call '^notify-send -u low dotfiles sync skipped'
    assert_file_contains "$LOG_FILE" 'local commits'
    assert_equal "$(git -C "$HOME/Projects/dotfiles" rev-parse HEAD)" "$clone_head"
}

@test "clone that cannot fast-forward skips with a notification and exits 0" {
    local clone_head
    # Rewrite the origin's history so the clone is not fast-forwardable
    # while having no local commits of its own.
    git -C "$ORIGIN" commit -q --amend -m "rewritten"
    clone_head="$(git -C "$HOME/Projects/dotfiles" rev-parse HEAD)"

    run dotfiles_sync "$MANIFEST"
    assert_success
    assert_stub_call '^notify-send -u low dotfiles sync skipped'
    assert_file_contains "$LOG_FILE" 'cannot fast-forward'
    assert_equal "$(git -C "$HOME/Projects/dotfiles" rev-parse HEAD)" "$clone_head"
}

@test "DOTFILES_SYNC_NOTIFY=0 in ~/.local_extras suppresses the notification" {
    printf 'DOTFILES_SYNC_NOTIFY=0\n' >"$HOME/.local_extras"
    printf 'junk\n' >>"$HOME/Projects/dotfiles/git/gitconfig"

    run dotfiles_sync "$MANIFEST"
    assert_success
    refute_stub_call 'notify-send'
    assert_file_contains "$LOG_FILE" 'skip'
}

@test "missing nvim still completes the sync" {
    hide_binary nvim

    run dotfiles_sync "$MANIFEST"
    assert_success
    assert_file_contains "$LOG_FILE" 'skipped Lazy restore'
    refute_stub_call 'notify-send'
}

@test "a missing clone is re-created before syncing" {
    rm -rf "$HOME/Projects/dotfiles"

    DOTFILES_REPO="$ORIGIN" run --separate-stderr dotfiles_sync "$MANIFEST"
    assert_success
    assert_dir_exists "$HOME/Projects/dotfiles"
    assert_link_exists "$XDG_CONFIG_HOME/btop"
    assert_file_exists "$HOME/.gitconfig"
    assert_file_contains "$LOG_FILE" 'done'
}
