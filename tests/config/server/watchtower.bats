#!/usr/bin/env bats
# Unit tests for src/scripts/config/server/watchtower.sh against a
# stateful docker stub (issue #113).
# shellcheck disable=SC2030,SC2031

setup() {
    load ../../helpers/setup
    common_setup
    WATCH_SCRIPT="$REAL_SCRIPTS_DIR/config/server/watchtower.sh"
    CONTAINERS="$SANDBOX/containers"
    export DOCKER_STUB_CONTAINERS="$CONTAINERS"
    make_docker_stub
}

teardown() {
    common_teardown
}

# Stateful docker stub: `info` honors DOCKER_STUB_INFO_RC, `ps -a` lists
# the containers file, and `run -d ... --name X` appends X to it so
# idempotence is observable without a daemon.
make_docker_stub() {
    mkdir -p "$SANDBOX/bin"
    cat >"$SANDBOX/bin/docker" <<'STUB'
#!/bin/bash
echo "docker $*" >>"${STUB_CALL_LOG:-/dev/null}"
containers_file="${DOCKER_STUB_CONTAINERS:-/dev/null}"
if [[ "$1" == "info" ]]; then
    exit "${DOCKER_STUB_INFO_RC:-0}"
fi
if [[ "$1 $2 $3" == "ps -a --format" ]]; then
    cat "$containers_file" 2>/dev/null
    exit 0
fi
if [[ "$1 $2" == "run -d" ]]; then
    prev=""
    name=""
    for arg in "$@"; do
        if [[ "$prev" == "--name" ]]; then
            name="$arg"
        fi
        prev="$arg"
    done
    printf '%s\n' "$name" >>"$containers_file" 2>/dev/null
    exit 0
fi
exit 0
STUB
    chmod +x "$SANDBOX/bin/docker"
}

@test "watchtower skips cleanly when docker is not on PATH" {
    local toolbox="$SANDBOX/toolbox"
    mkdir -p "$toolbox"
    ln -s "$(command -v bash)" "$toolbox/bash"
    run env PATH="$toolbox" bash "$WATCH_SCRIPT"
    assert_success
    refute_stub_call 'docker '
}

@test "watchtower skips cleanly when the docker daemon is unreachable" {
    export DOCKER_STUB_INFO_RC=1
    run env PATH="$SANDBOX/bin:/usr/bin:/bin" bash "$WATCH_SCRIPT"
    assert_success
    assert_stub_call '^docker info$'
    refute_stub_call '^docker run -d'
}

@test "watchtower creates the weekly container when absent" {
    run env PATH="$SANDBOX/bin:/usr/bin:/bin" bash "$WATCH_SCRIPT"
    assert_success
    assert_stub_call '^docker ps -a --format \{\{\.Names\}\}$'
    assert_stub_call '^docker run -d --name watchtower --restart unless-stopped -v /var/run/docker\.sock:/var/run/docker\.sock containrrr/watchtower:latest --cleanup --schedule 0 15 3 \* \* 0$'
    run grep -qx watchtower "$CONTAINERS"
    assert_success
}

@test "watchtower never recreates an existing container" {
    printf 'watchtower\n' >"$CONTAINERS"
    run env PATH="$SANDBOX/bin:/usr/bin:/bin" bash "$WATCH_SCRIPT"
    assert_success
    assert_stub_call '^docker ps -a --format \{\{\.Names\}\}$'
    refute_stub_call '^docker run -d'
}

@test "watchtower honors SERVER_WATCHTOWER_SCHEDULE from the extras file" {
    printf 'SERVER_WATCHTOWER_SCHEDULE="0 30 4 * * 1"\n' >"$HOME/.server-extras"
    run env PATH="$SANDBOX/bin:/usr/bin:/bin" bash "$WATCH_SCRIPT"
    assert_success
    assert_stub_call '^docker run -d .* --cleanup --schedule 0 30 4 \* \* 1$'
}
