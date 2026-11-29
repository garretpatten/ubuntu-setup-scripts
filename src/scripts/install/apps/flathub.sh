#!/bin/bash
# Flathub remote for flatpak (flatpak itself comes from base.packages).

flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo || true
