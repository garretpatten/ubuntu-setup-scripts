#!/bin/bash
# opencode CLI from the official installer (installs to ~/.opencode/bin).
# PATH wiring lives in the dotfiles .zshrc.

if [[ -x "$HOME/.opencode/bin/opencode" ]]; then
    exit 0
fi

curl -fsSL --retry 5 --retry-delay 2 https://opencode.ai/install | bash || true
