#!/bin/bash
# semgrep via pipx; PEP 668 (Ubuntu 24.04+) blocks plain `pip3 install --user`
# (see setup_errors.log from the 2026-06-02 run).

if command -v semgrep >/dev/null 2>&1; then
    exit 0
fi

if command -v pipx >/dev/null 2>&1; then
    pipx install semgrep || true
else
    pip3 install --user --break-system-packages semgrep || true
fi
