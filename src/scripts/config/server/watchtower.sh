#!/bin/bash

# Watchtower auto-updates running containers on a weekly schedule (issue
# #113). Idempotent: an existing watchtower container is never recreated —
# to change SERVER_WATCHTOWER_SCHEDULE, edit ~/.server-extras, then
# `docker rm watchtower` and re-provision. Opt a container out with the
# com.centurylinklabs.watchtower.enable=false label. The image tracks
# latest on purpose: its job is following moving tags, and host packages
# stay governed by the 7-day apt cooldown.

command -v docker >/dev/null 2>&1 || exit 0
docker info >/dev/null 2>&1 || exit 0

SERVER_WATCHTOWER_SCHEDULE="${SERVER_WATCHTOWER_SCHEDULE:-0 15 3 * * 0}"
server_extras="$HOME/.server-extras"
if [[ -f "$server_extras" ]]; then
    # shellcheck source=/dev/null
    . "$server_extras"
fi

if docker ps -a --format '{{.Names}}' | grep -qx watchtower; then
    exit 0
fi

docker run -d --name watchtower --restart unless-stopped \
    -v /var/run/docker.sock:/var/run/docker.sock \
    containrrr/watchtower:latest \
    --cleanup --schedule "$SERVER_WATCHTOWER_SCHEDULE" || true
