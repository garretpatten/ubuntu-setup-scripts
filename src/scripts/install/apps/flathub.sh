#!/bin/bash
# Flathub remote for flatpak (flatpak itself comes from base.packages).
# The remote is a system remote (as on the reference machine); sudo is
# required because headless systems have no polkit to authorize the
# ConfigureRemote operation for a regular user.
#
# https://flathub.org/repo/flathub.flatpakrepo redirects to dl.flathub.org,
# and flatpak's own HTTP client can hit a redirect loop on some runners
# ("[47] Number of redirects hit maximum amount"). curl follows the same
# redirect fine, so the file is downloaded first and the remote added from
# the local copy; the direct flatpak URL stays as a fallback. The remote
# is verified at the end and a failure is loud: the install run continues
# (this is a best-effort async script) but validation fails on the
# missing remote, so the log has to show why.

repo_file="$(mktemp)"
trap 'rm -f "$repo_file"' EXIT

remote_added=0
for _ in 1 2 3; do
    if curl -fsSL --retry 3 --retry-delay 2 --retry-max-time 60 --retry-all-errors \
        https://flathub.org/repo/flathub.flatpakrepo -o "$repo_file" &&
        [[ -s "$repo_file" ]] &&
        sudo flatpak remote-add --if-not-exists --from flathub "$repo_file"; then
        remote_added=1
        break
    fi
    sleep 2
done

# Fallback: let flatpak fetch the URL itself (pre-redirect-loop behaviour).
if [[ "$remote_added" -ne 1 ]]; then
    sudo flatpak remote-add --if-not-exists flathub \
        https://flathub.org/repo/flathub.flatpakrepo >/dev/null 2>&1 || true
fi

if ! flatpak remotes 2>/dev/null | grep -q '^flathub'; then
    echo "ERROR: the flathub remote could not be added; install validation will fail" >&2
    exit 1
fi
