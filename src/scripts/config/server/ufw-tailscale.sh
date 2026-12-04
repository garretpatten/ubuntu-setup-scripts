#!/bin/bash

# Allow all inbound traffic from the tailnet on the Tailscale interface
# (issue #113): Tailscale SSH and tailnet-only services stay reachable
# while nothing listens publicly — the default deny incoming from
# config/security/ufw-rules.sh stays in place. Keyed to the interface
# name, so the rule works even before tailscale0 exists.

command -v ufw >/dev/null 2>&1 || exit 0

sudo ufw allow in on tailscale0 comment 'tailscale' || true
