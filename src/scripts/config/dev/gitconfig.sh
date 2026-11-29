#!/bin/bash

credential_helper="/usr/share/doc/git/contrib/credential/libsecret/git-credential-libsecret"
if [[ -x "$credential_helper" ]]; then
    git config --global credential.helper "$credential_helper"
fi

# Shared Git pre-commit hook (symlinked by config/dotfiles.sh)
if ! git config --global core.hooksPath >/dev/null 2>&1; then
    git config --global core.hooksPath "$HOME/.config/githooks"
fi

# Always ensure the reference settings; every call is idempotent so
# machines with an existing ~/.gitconfig converge too.
git config --global http.postBuffer 157286400
git config --global pack.window 1
git config --global user.email "garret.patten@proton.me"
git config --global user.name "Garret Patten"
git config --global pull.rebase false
git config --global init.defaultBranch master
git config --global user.signingkey 64E5152761C10A3B
git config --global commit.gpgsign true

git config --global credential.https://github.com.useHttpPath true
# Reset the per-URL helper list, then add the gh CLI helper so it overrides
# the libsecret helper for github.com only; the empty entry must stay first.
git config --global --replace-all credential.https://github.com.helper ""
git config --global --add credential.https://github.com.helper "!/usr/bin/gh auth git-credential"
git config --global --replace-all credential.https://gist.github.com.helper ""
git config --global --add credential.https://gist.github.com.helper "!/usr/bin/gh auth git-credential"
