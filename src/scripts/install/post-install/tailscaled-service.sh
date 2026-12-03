#!/bin/bash

command -v tailscale >/dev/null 2>&1 || exit 0
sudo systemctl enable tailscaled || true
sudo systemctl start tailscaled || true
