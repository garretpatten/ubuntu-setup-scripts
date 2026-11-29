#!/usr/bin/env bats
# Unit tests for src/scripts/lib/projects.sh.

setup() {
    load ../helpers/setup
    common_setup
    # shellcheck source=../../src/scripts/lib/projects.sh
    source "$REAL_SCRIPTS_DIR/lib/projects.sh"

    MARKER="$SANDBOX/marker"
    export MARKER
}

teardown() {
    common_teardown
}

# seed_system_scripts <dir> = create a local git repo that stands in for
# garretpatten/system-scripts. The fake clone-all.sh records the environment
# run_clone_all handed it, so tests can assert the delegation contract.
seed_system_scripts() {
    local dir="$1"
    mkdir -p "$dir/git-scripts"
    cat >"$dir/git-scripts/clone-all.sh" <<'EOF'
#!/bin/bash
printf 'projects_dir=%s\nusername=%s\n' "$PROJECTS_DIR" "$GITHUB_USERNAME" >"$MARKER"
EOF
    git -C "$dir" init -q
    git -C "$dir" add -A
    git -C "$dir" commit -q -m "seed"
}

@test "ensure_system_scripts_clone clones a missing checkout" {
    seed_system_scripts "$SANDBOX/system-scripts-seed"
    SYSTEM_SCRIPTS_REPO="$SANDBOX/system-scripts-seed" run ensure_system_scripts_clone
    assert_success
    assert_file_exists "$HOME/Projects/system-scripts/git-scripts/clone-all.sh"
}

@test "ensure_system_scripts_clone skips an existing checkout" {
    mkdir -p "$HOME/Projects/system-scripts"
    printf 'keep\n' >"$HOME/Projects/system-scripts/local-only"
    run ensure_system_scripts_clone
    assert_success
    assert_file_exists "$HOME/Projects/system-scripts/local-only"
}

@test "run_clone_all delegates to clone-all.sh with pinned env" {
    seed_system_scripts "$HOME/Projects/system-scripts"
    run run_clone_all
    assert_success
    assert_equal "$(<"$MARKER")" "projects_dir=$HOME/Projects
username=garretpatten"
}

@test "run_clone_all honors an existing GITHUB_USERNAME" {
    seed_system_scripts "$HOME/Projects/system-scripts"
    GITHUB_USERNAME=custom run run_clone_all
    assert_success
    assert_file_contains "$MARKER" "username=custom"
}

@test "run_clone_all fails when clone-all.sh is missing" {
    mkdir -p "$HOME/Projects/system-scripts"
    run run_clone_all
    assert_failure
    assert_file_not_exists "$MARKER"
}

@test "run_clone_all fails when the bootstrap clone fails" {
    SYSTEM_SCRIPTS_REPO="$SANDBOX/no-such-repo" run run_clone_all
    assert_failure
    assert_dir_not_exists "$HOME/Projects/system-scripts"
}
