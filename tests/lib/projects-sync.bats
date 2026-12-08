#!/usr/bin/env bats
# Unit tests for src/scripts/lib/projects-sync.sh (issue #124 job
# semantics: sync-all runs across ~/Projects with the directory passed
# explicitly, failures are handled without blocking the dotfiles
# convergence, and the notify gate honors PROJECTS_SYNC_NOTIFY).

setup() {
    load ../helpers/setup
    common_setup
    # The parent shell may leak sync-policy variables (e.g. an exported
    # PROJECTS_SYNC_NOTIFY=0 from ~/.local_extras) that would suppress the
    # notification under test; the sandbox tests a fresh machine's
    # defaults. The same applies to clone-location overrides.
    unset PROJECTS_SYNC_NOTIFY SYSTEM_SCRIPTS_HOME SYSTEM_SCRIPTS_REPO \
        DOTFILES_SYNC_NOTIFY DOTFILES_HOME DOTFILES_REPO
    # shellcheck source=../../src/scripts/lib/download.sh
    source "$REAL_SCRIPTS_DIR/lib/download.sh"
    # shellcheck source=../../src/scripts/lib/dotfiles-install.sh
    source "$REAL_SCRIPTS_DIR/lib/dotfiles-install.sh"
    # shellcheck source=../../src/scripts/lib/projects.sh
    source "$REAL_SCRIPTS_DIR/lib/projects.sh"
    # shellcheck source=../../src/scripts/lib/dotfiles-sync.sh
    source "$REAL_SCRIPTS_DIR/lib/dotfiles-sync.sh"
    # shellcheck source=../../src/scripts/lib/projects-sync.sh
    source "$REAL_SCRIPTS_DIR/lib/projects-sync.sh"

    # Model the real machine: a working dotfiles clone at
    # ~/Projects/dotfiles with a local origin (no network), seeded from
    # the dotfiles fixtures.
    ORIGIN="$SANDBOX/dotfiles-origin"
    cp -a "$FIXTURES_DIR/dotfiles" "$ORIGIN"
    git -C "$ORIGIN" init -q
    git -C "$ORIGIN" add -A
    git -C "$ORIGIN" commit -q -m "fixture"
    git clone -q "$ORIGIN" "$HOME/Projects/dotfiles"

    export XDG_CONFIG_HOME="$HOME/.config"
    export XDG_STATE_HOME="$SANDBOX/state"
    PROJECTS_LOG="$XDG_STATE_HOME/projects-sync.log"
    DOTFILES_LOG="$XDG_STATE_HOME/dotfiles-sync.log"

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

    # Seed the system-scripts checkout with a fake sync-all.sh that
    # records the delegation contract (argv + environment) into MARKER.
    MARKER="$SANDBOX/marker"
    export MARKER
    mkdir -p "$HOME/Projects/system-scripts/git-scripts"
    cat >"$HOME/Projects/system-scripts/git-scripts/sync-all.sh" <<'EOF'
#!/bin/bash
printf 'argv=%s\nprojects_dir=%s\n' "$*" "$PROJECTS_DIR" >"$MARKER"
EOF
    chmod +x "$HOME/Projects/system-scripts/git-scripts/sync-all.sh"
}

teardown() {
    common_teardown
}

@test "projects_sync delegates to sync-all with the projects dir explicit, then converges dotfiles" {
    run projects_sync "$MANIFEST"
    assert_success
    # The directory is passed explicitly so sync-all can never prompt.
    assert_file_contains "$MARKER" "argv=$HOME/Projects"
    # The dotfiles convergence still ran after the all-repo pull.
    assert_link_exists "$XDG_CONFIG_HOME/btop"
    assert_file_exists "$HOME/.gitconfig"
    assert_stub_call '^nvim --headless \+Lazy! restore \+qa$'
    assert_file_exists "$PROJECTS_LOG"
    assert_file_contains "$PROJECTS_LOG" 'sync-all: ok'
    assert_file_contains "$DOTFILES_LOG" 'done'
}

@test "a sync-all failure is handled: notify, exit 0, dotfiles convergence still runs" {
    printf '#!/bin/bash\nexit 1\n' \
        >"$HOME/Projects/system-scripts/git-scripts/sync-all.sh"

    run projects_sync "$MANIFEST"
    assert_success
    assert_stub_call '^notify-send -u low projects sync: some repos failed'
    assert_file_contains "$PROJECTS_LOG" 'sync-all failed'
    assert_link_exists "$XDG_CONFIG_HOME/btop"
    assert_file_contains "$DOTFILES_LOG" 'done'
}

@test "a missing sync-all script notifies and continues" {
    rm "$HOME/Projects/system-scripts/git-scripts/sync-all.sh"

    run projects_sync "$MANIFEST"
    assert_success
    assert_stub_call '^notify-send -u low projects sync failed'
    assert_file_contains "$PROJECTS_LOG" 'not found'
    assert_link_exists "$XDG_CONFIG_HOME/btop"
    assert_file_contains "$DOTFILES_LOG" 'done'
}

@test "PROJECTS_SYNC_NOTIFY=0 in ~/.local_extras suppresses the notification" {
    printf '#!/bin/bash\nexit 1\n' \
        >"$HOME/Projects/system-scripts/git-scripts/sync-all.sh"
    printf 'PROJECTS_SYNC_NOTIFY=0\n' >"$HOME/.local_extras"

    run projects_sync "$MANIFEST"
    assert_success
    refute_stub_call 'notify-send'
    assert_file_contains "$PROJECTS_LOG" 'sync-all failed'
}

@test "a missing system-scripts checkout is bootstrapped before syncing" {
    rm -rf "$HOME/Projects/system-scripts"
    mkdir -p "$SANDBOX/system-scripts-seed/git-scripts"
    cat >"$SANDBOX/system-scripts-seed/git-scripts/sync-all.sh" <<'EOF'
#!/bin/bash
printf 'argv=%s\nprojects_dir=%s\n' "$*" "$PROJECTS_DIR" >"$MARKER"
EOF
    git -C "$SANDBOX/system-scripts-seed" init -q
    git -C "$SANDBOX/system-scripts-seed" add -A
    git -C "$SANDBOX/system-scripts-seed" commit -q -m "seed"

    SYSTEM_SCRIPTS_REPO="$SANDBOX/system-scripts-seed" \
        run --separate-stderr projects_sync "$MANIFEST"
    assert_success
    assert_dir_exists "$HOME/Projects/system-scripts"
    assert_file_contains "$MARKER" "argv=$HOME/Projects"
    assert_file_contains "$PROJECTS_LOG" 'sync-all: ok'
}
