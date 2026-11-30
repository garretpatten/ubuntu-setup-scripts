#!/bin/bash

FAILURES=0

section() {
    printf '\n== %s ==\n' "$1"
}

pass() {
    local name="$1"
    local detail="${2:-}"
    if [[ -n "$detail" ]]; then
        printf '  ok  %-28s %s\n' "$name" "$detail"
    else
        printf '  ok  %s\n' "$name"
    fi
}

fail() {
    local name="$1"
    local detail="${2:-not found}"
    printf '  FAIL %-28s %s\n' "$name" "$detail" >&2
    FAILURES=$((FAILURES + 1))
}

version_of() {
    local cmd=("$@")
    "${cmd[@]}" 2>/dev/null | head -n1 | tr -d '\r' || true
}

check_version() {
    local name="$1"
    shift
    local rc=0
    "$@" >/dev/null 2>&1 || rc=$?
    if [[ "$rc" -eq 0 ]]; then
        pass "$name" "$(version_of "$@")"
    else
        fail "$name" "expected: $*"
    fi
}

check_command() {
    local name="$1"
    local bin="$2"
    if command -v "$bin" >/dev/null 2>&1; then
        pass "$name" "$(command -v "$bin")"
    else
        fail "$name" "command not in PATH: $bin"
    fi
}

check_dpkg() {
    local name="$1"
    local pkg="$2"
    if dpkg -s "$pkg" >/dev/null 2>&1; then
        pass "$name" "$(dpkg -s "$pkg" 2>/dev/null | awk -F': ' '/^Version:/{print $2; exit}')"
    else
        fail "$name" "dpkg package missing: $pkg"
    fi
}

check_path() {
    local name="$1"
    local path="$2"
    if [[ -e "$path" ]]; then
        pass "$name" "$path"
    else
        fail "$name" "missing path: $path"
    fi
}

# Standalone dotfiles clone: ~/.dotfiles_path when provisioning wrote it,
# else the canonical ~/Projects/dotfiles.
clone_root() {
    local root
    if [[ -r "$HOME/.dotfiles_path" ]]; then
        root="$(tr -d '[:space:]' <"$HOME/.dotfiles_path")"
        if [[ -n "$root" ]]; then
            printf '%s' "$root"
            return 0
        fi
    fi
    printf '%s' "$HOME/Projects/dotfiles"
}

# Assert a path exists and resolves (through any symlink chain) into the
# dotfiles clone — Tier-1 dirs, files inside them, and hybrid links.
check_clone_path() {
    local name="$1"
    local path="$2"
    local clone resolved
    if [[ ! -e "$path" ]]; then
        fail "$name" "missing path: $path"
        return 0
    fi
    clone="$(clone_root)"
    resolved="$(readlink -f "$path")"
    if [[ "$resolved" == "$clone"* ]]; then
        pass "$name" "$path -> $resolved"
    else
        fail "$name" "not linked into the clone: $path"
    fi
}

# Exact-match gsettings value check; expected uses gsettings-get repr
# ("'string'", "true", "uint32 300", "['a', 'b']", ...).
check_gsetting() {
    local name="$1"
    local schema="$2"
    local key="$3"
    local expected="$4"
    local actual
    actual="$(gsettings get "$schema" "$key" 2>/dev/null)"
    if [[ "$actual" == "$expected" ]]; then
        pass "$name" "$actual"
    else
        fail "$name" "expected $schema $key = $expected, got ${actual:-unset}"
    fi
}

snap_installed() {
    local snap_name="$1"
    snap list "$snap_name" 2>/dev/null | grep -q "^${snap_name} "
}

finish_validation() {
    local label="$1"
    printf '\n'
    if [[ "$FAILURES" -gt 0 ]]; then
        printf '%s failed: %d check(s).\n' "$label" "$FAILURES" >&2
        exit 1
    fi
    printf '%s passed.\n' "$label"
}
