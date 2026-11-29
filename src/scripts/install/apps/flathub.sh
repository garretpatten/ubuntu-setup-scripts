#!/bin/bash
# Flathub remote for flatpak (flatpak itself comes from base.packages).
# The remote is a system remote (as on the reference machine); sudo is
# required because headless systems have no polkit to authorize the
# ConfigureRemote operation for a regular user.

sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo || true
