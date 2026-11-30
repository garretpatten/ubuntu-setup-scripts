#!/usr/bin/env bats
# Unit tests for src/scripts/lib/dotfiles-install.sh.

setup() {
    load ../helpers/setup
    common_setup
    # shellcheck source=../../src/scripts/lib/download.sh
    source "$REAL_SCRIPTS_DIR/lib/download.sh"
    # shellcheck source=../../src/scripts/lib/dotfiles-install.sh
    source "$REAL_SCRIPTS_DIR/lib/dotfiles-install.sh"

    PROJECT_ROOT="$SANDBOX/project"
    export PROJECT_ROOT
    # Model the real machine: dotfiles live in a standalone clone under HOME.
    mkdir -p "$HOME/Projects/dotfiles"
    cp -a "$FIXTURES_DIR/dotfiles/." "$HOME/Projects/dotfiles/"
    XDG_CONFIG_HOME="$HOME/.config"
    export XDG_CONFIG_HOME
}

teardown() {
    common_teardown
}

@test "expand_home_path leaves a non-tilde path unchanged" {
    run expand_home_path "/tmp/example"
    assert_success
    assert_output "/tmp/example"
}

@test "expand_home_path expands a lone tilde to HOME" {
    run expand_home_path "~"
    assert_success
    assert_output "$HOME"
}

@test "expand_home_path expands ~/relative to HOME" {
    # Literal tilde path: expand_home_path must expand it, not the shell.
    # shellcheck disable=SC2088
    run expand_home_path "~/.gitconfig"
    assert_success
    assert_output "$HOME/.gitconfig"
}

@test "expand_home_path does not expand ~user paths" {
    run expand_home_path "~someone/file"
    assert_success
    assert_output "~someone/file"
}

@test "dotfiles_root returns the standalone clone at ~/Projects/dotfiles" {
    run dotfiles_root
    assert_success
    assert_equal "$output" "$HOME/Projects/dotfiles"
}

@test "dotfiles_root clones the dotfiles repo when the clone is missing" {
    rm -rf "$HOME/Projects/dotfiles"
    seed="$SANDBOX/dotfiles-seed"
    cp -a "$FIXTURES_DIR/dotfiles" "$seed"
    git -C "$seed" init -q
    git -C "$seed" add -A
    git -C "$seed" commit -q -m "fixture"
    DOTFILES_REPO="$seed" run --separate-stderr dotfiles_root
    assert_success
    assert_equal "$output" "$HOME/Projects/dotfiles"
    assert_file_exists "$HOME/Projects/dotfiles/config/btop/btop.conf"
}

@test "ensure_dotfiles_clone succeeds when the clone exists" {
    run ensure_dotfiles_clone
    assert_success
    assert_file_exists "$HOME/.dotfiles_path"
    assert_file_contains "$HOME/.dotfiles_path" "$HOME/Projects/dotfiles"
}

@test "dotfiles_root honors the DOTFILES_HOME override" {
    DOTFILES_HOME="$SANDBOX/custom-dotfiles"
    export DOTFILES_HOME
    mkdir -p "$DOTFILES_HOME"
    run dotfiles_root
    assert_success
    assert_equal "$output" "$SANDBOX/custom-dotfiles"
}

@test "copy_dotfile_file copies when the destination is missing" {
    run copy_dotfile_file git/gitconfig ~/.gitconfig
    assert_success
    assert_file_exists "$HOME/.gitconfig"
    assert_file_contains "$HOME/.gitconfig" "name = Test"
}

@test "copy_dotfile_file is idempotent and does not overwrite" {
    mkdir -p "$HOME"
    printf 'existing\n' >"$HOME/.gitconfig"
    run copy_dotfile_file git/gitconfig ~/.gitconfig
    assert_success
    assert_file_contains "$HOME/.gitconfig" "existing"
    run grep -F "name = Test" "$HOME/.gitconfig"
    assert_failure
}

@test "link_dotfiles_xdg_config_dirs no-ops when the config tree is missing" {
    rm -rf "$HOME/Projects/dotfiles/config"
    run link_dotfiles_xdg_config_dirs
    assert_success
    assert_dir_not_exists "$XDG_CONFIG_HOME/btop"
}

@test "link_dotfiles_xdg_config_dirs symlinks each config app directory" {
    run link_dotfiles_xdg_config_dirs
    assert_success
    assert_link_exists "$XDG_CONFIG_HOME/btop"
    assert_file_exists "$XDG_CONFIG_HOME/btop/btop.conf"
    src_btop="$(cd "$HOME/Projects/dotfiles/config/btop" && pwd)"
    assert_equal "$(readlink "$XDG_CONFIG_HOME/btop")" "$src_btop"
}

@test "link_dotfiles_xdg_config_dirs skips the hybrid apps" {
    run link_dotfiles_xdg_config_dirs
    assert_success
    assert_not_exists "$XDG_CONFIG_HOME/ghostty"
    assert_not_exists "$XDG_CONFIG_HOME/opencode"
}

@test "link_dotfiles_xdg_config_dirs backs up an existing directory then symlinks" {
    mkdir -p "$XDG_CONFIG_HOME/btop"
    printf 'mine\n' >"$XDG_CONFIG_HOME/btop/btop.conf"
    run --separate-stderr link_dotfiles_xdg_config_dirs
    assert_success
    assert_link_exists "$XDG_CONFIG_HOME/btop"
    assert_file_contains "$XDG_CONFIG_HOME/btop/btop.conf" "theme = default"
    bak="$(find "$XDG_CONFIG_HOME" -maxdepth 1 -type d -name 'btop.dotfiles-bak-*')"
    assert [ -n "$bak" ]
    assert_file_contains "$bak/btop.conf" "mine"
}

@test "link_dotfiles_xdg_config_dirs skips a symlink that already points at the source" {
    src_btop="$(cd "$HOME/Projects/dotfiles/config/btop" && pwd)"
    mkdir -p "$XDG_CONFIG_HOME"
    ln -s "$src_btop" "$XDG_CONFIG_HOME/btop"
    run link_dotfiles_xdg_config_dirs
    assert_success
    assert_equal "$(readlink "$XDG_CONFIG_HOME/btop")" "$src_btop"
}

@test "link_opencode_hybrid links config entries into a real dir" {
    run link_opencode_hybrid
    assert_success
    assert_dir_exists "$XDG_CONFIG_HOME/opencode"
    assert_link_exists "$XDG_CONFIG_HOME/opencode/AGENTS.md"
    assert_link_exists "$XDG_CONFIG_HOME/opencode/commands"
    assert_link_exists "$XDG_CONFIG_HOME/opencode/skills"
    assert_link_exists "$XDG_CONFIG_HOME/opencode/opencode.jsonc"
    assert_link_exists "$XDG_CONFIG_HOME/opencode/cli.json"
}

@test "link_ghostty_hybrid writes a real dir with an entry and themes link" {
    run link_ghostty_hybrid
    assert_success
    assert_dir_exists "$XDG_CONFIG_HOME/ghostty"
    assert_file_exists "$XDG_CONFIG_HOME/ghostty/config"
    assert_file_contains "$XDG_CONFIG_HOME/ghostty/config" "config-file = $HOME/Projects/dotfiles/config/ghostty/base.conf"
    assert_link_exists "$XDG_CONFIG_HOME/ghostty/themes"
}

@test "link_ghostty_hybrid replaces a whole-dir symlink from an earlier layout" {
    mkdir -p "$XDG_CONFIG_HOME"
    ln -s "$HOME/Projects/dotfiles/config/ghostty" "$XDG_CONFIG_HOME/ghostty"
    run link_ghostty_hybrid
    assert_success
    assert_dir_exists "$XDG_CONFIG_HOME/ghostty"
    assert_file_exists "$XDG_CONFIG_HOME/ghostty/config"
}

@test "link_dotfile_file symlinks from the clone" {
    run link_dotfile_file shell/zshrc ~/.zshrc
    assert_success
    assert_link_exists "$HOME/.zshrc"
    assert_file_contains "$HOME/.zshrc" "zshrc fixture"
}

@test "link_dotfile_file backs up an existing file then links" {
    printf 'existing\n' >"$HOME/.zshrc"
    run --separate-stderr link_dotfile_file shell/zshrc ~/.zshrc
    assert_success
    assert_link_exists "$HOME/.zshrc"
    assert_file_contains "$HOME/.zshrc" "zshrc fixture"
    bak="$(find "$HOME" -maxdepth 1 -name '.zshrc.dotfiles-bak-*')"
    assert [ -n "$bak" ]
    assert_file_contains "$bak" "existing"
}

@test "link_dotfile_file is idempotent for a correct link" {
    ln -s "$HOME/Projects/dotfiles/shell/zshrc" "$HOME/.zshrc"
    run link_dotfile_file shell/zshrc ~/.zshrc
    assert_success
    assert_equal "$(readlink "$HOME/.zshrc")" "$HOME/Projects/dotfiles/shell/zshrc"
}

@test "remove_tmux_shim backs up a stale ~/.tmux.conf" {
    printf 'source-file old\n' >"$HOME/.tmux.conf"
    run remove_tmux_shim
    assert_success
    assert_not_exists "$HOME/.tmux.conf"
    bak="$(find "$HOME" -maxdepth 1 -name '.tmux.conf.dotfiles-bak-*')"
    assert [ -n "$bak" ]
}

@test "remove_tmux_shim no-ops without a shim" {
    run remove_tmux_shim
    assert_success
    assert_not_exists "$HOME/.tmux.conf"
}

@test "install_dotfiles_from_manifest links link entries" {
    run install_dotfiles_from_manifest "$FIXTURES_DIR/dotfiles.manifest"
    assert_success
    assert_link_exists "$HOME/.gitconfig-link"
    assert_file_contains "$HOME/.gitconfig-link" "name = Test"
}

@test "install_dotfiles_from_manifest copies file entries and skips comments" {
    run install_dotfiles_from_manifest "$FIXTURES_DIR/dotfiles.manifest"
    assert_success
    assert_file_exists "$HOME/.gitconfig"
    assert_file_exists "$HOME/.zshrc"
    assert_file_contains "$HOME/.zshrc" "zshrc fixture"
}

@test "install_dotfiles_from_manifest downloads url entries" {
    run install_dotfiles_from_manifest "$FIXTURES_DIR/dotfiles.manifest"
    assert_success
    assert_file_exists "$HOME/.local/share/backgrounds/test-wallpaper.png"
    assert_file_contains "$HOME/.local/share/backgrounds/test-wallpaper.png" "stub body"
}

@test "install_dotfiles_from_manifest fails when a url entry fails verification" {
    manifest="$SANDBOX/bad.manifest"
    printf 'url https://wallpaper.invalid/wallpaper.png %s ~/backgrounds.png\n' \
        "0000000000000000000000000000000000000000000000000000000000000000" >"$manifest"
    run install_dotfiles_from_manifest "$manifest"
    assert_failure
    assert_file_not_exists "$HOME/backgrounds.png"
}

@test "download_dotfile_url downloads and verifies the pinned content" {
    expected="$(printf 'stub body\n' | sha256sum | awk '{print $1}')"
    run download_dotfile_url https://wallpaper.invalid/wallpaper.png "$expected" \
        ~/.local/share/backgrounds/wallpaper.png
    assert_success
    assert_file_exists "$HOME/.local/share/backgrounds/wallpaper.png"
    assert_file_contains "$HOME/.local/share/backgrounds/wallpaper.png" "stub body"
    assert_stub_call "curl .*wallpaper\\.invalid"
}

@test "download_dotfile_url skips the download when the destination matches" {
    expected="$(printf 'stub body\n' | sha256sum | awk '{print $1}')"
    mkdir -p "$HOME/.local/share/backgrounds"
    printf 'stub body\n' >"$HOME/.local/share/backgrounds/wallpaper.png"
    run download_dotfile_url https://wallpaper.invalid/wallpaper.png "$expected" \
        ~/.local/share/backgrounds/wallpaper.png
    assert_success
    assert_file_contains "$HOME/.local/share/backgrounds/wallpaper.png" "stub body"
    refute_stub_call "curl"
}

@test "download_dotfile_url replaces a corrupted destination" {
    expected="$(printf 'stub body\n' | sha256sum | awk '{print $1}')"
    mkdir -p "$HOME/.local/share/backgrounds"
    printf 'corrupted\n' >"$HOME/.local/share/backgrounds/wallpaper.png"
    run download_dotfile_url https://wallpaper.invalid/wallpaper.png "$expected" \
        ~/.local/share/backgrounds/wallpaper.png
    assert_success
    assert_file_contains "$HOME/.local/share/backgrounds/wallpaper.png" "stub body"
}

@test "download_dotfile_url fails on a checksum mismatch" {
    run download_dotfile_url https://wallpaper.invalid/wallpaper.png \
        0000000000000000000000000000000000000000000000000000000000000000 \
        ~/.local/share/backgrounds/wallpaper.png
    assert_failure
    assert_file_not_exists "$HOME/.local/share/backgrounds/wallpaper.png"
}

@test "download_dotfile_url fails when the download fails" {
    export CURL_STUB_MODE=fail
    run download_dotfile_url https://wallpaper.invalid/wallpaper.png \
        "$(printf 'stub body\n' | sha256sum | awk '{print $1}')" \
        ~/.local/share/backgrounds/wallpaper.png
    assert_failure
    assert_file_not_exists "$HOME/.local/share/backgrounds/wallpaper.png"
}
