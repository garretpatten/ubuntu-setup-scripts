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
# Placeholder signing key: a fresh GPG key is created per machine, so the
# real key ID must be set here (or via `git config --global user.signingkey`)
# after provisioning. commit.gpgsign is only enabled when a matching key
# exists, otherwise signed commits would fail until the key is configured.
# The placeholder is written only when no key is configured, so config
# re-runs never clobber a per-machine key that already signs (validation
# also expects a non-empty user.signingkey).
if [[ -z "$(git config --global --get user.signingkey 2>/dev/null)" ]]; then
    git config --global user.signingkey PLACEHOLDER_SIGNING_KEY
fi
if echo test | gpg --batch --yes --clearsign -u "$(git config --global --get user.signingkey)" >/dev/null 2>&1; then
    git config --global commit.gpgsign true
else
    git config --global --unset-all commit.gpgsign || true
fi

# GitHub credentials: the global libsecret helper configured above also
# serves github.com and gist.github.com, so one keyring credential covers
# every repo. Remove any legacy gh CLI override (gh's `auth login` writes
# a helper reset + useHttpPath that would bypass libsecret and leave
# machines prompting for a password once gh logs out).
git config --global --unset-all credential.https://github.com.helper || true
git config --global --unset-all credential.https://github.com.useHttpPath || true
git config --global --unset-all credential.https://gist.github.com.helper || true
git config --global --unset-all credential.https://gist.github.com.useHttpPath || true
