#!/bin/bash

# Machine-local gmail MCP server for the scheduled email automations
# (Morning Brief, Cyber Security Morning Brief, Weekly Market Wrap): a
# remote MCP entry in /etc/opencode/opencode.jsonc — the system config
# directory, which outranks the global config and lives outside the
# dotfiles repo. Not part of the committed config variants; the shape and
# rationale are documented in dotfiles docs/opencode/README.md. Best-effort
# like the other server extras: an existing rule is never rewritten, and a
# file without the gmail server is reported rather than merged. Two
# one-time manual steps remain after provisioning: enabling the
# gmailmcp.googleapis.com API in the Google Cloud project, and running
# /mcps sign-in for gmail once (Google OAuth credentials come from
# ~/.local_extras via the service env persisted by
# config/server/opencode-service.sh).

command -v sudo >/dev/null 2>&1 || exit 0

target="/etc/opencode/opencode.jsonc"

if sudo test -f "$target" 2>/dev/null; then
    if sudo grep -q 'gmailmcp.googleapis.com' "$target" 2>/dev/null; then
        : # already provisioned by a previous run
    else
        echo "/etc/opencode/opencode.jsonc exists without the gmail server;" \
            "not merging — add the gmail server block by hand" >&2
    fi
    exit 0
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
cat >"$tmp" <<'EOF'
{
    "$schema": "https://opencode.ai/config.json",
    "mcp": {
        "servers": {
            "gmail": {
                "type": "remote",
                "url": "https://gmailmcp.googleapis.com/mcp/v1",
                "oauth": {
                    "client_id": "{env:GOOGLE_OAUTH_CLIENT_ID}",
                    "client_secret": "{env:GOOGLE_OAUTH_CLIENT_SECRET}",
                    "scope": "https://www.googleapis.com/auth/gmail.modify offline_access",
                    "redirect_uri": "http://127.0.0.1:19876/callback",
                    "callback_port": 19876
                }
            }
        }
    },
    "permissions": [
        { "action": "gmail_*", "resource": "*", "effect": "ask" },
        { "action": "gmail_get_*", "resource": "*", "effect": "allow" },
        { "action": "gmail_list_*", "resource": "*", "effect": "allow" },
        { "action": "gmail_search_*", "resource": "*", "effect": "allow" },
        { "action": "gmail_send_message", "resource": "*", "effect": "allow" }
    ]
}
EOF

# The generated file is pure JSON (no comments); validate before install
# the way the sudoers rule is validated with visudo.
if command -v jq >/dev/null 2>&1 && ! jq -e . "$tmp" >/dev/null 2>&1; then
    echo "generated /etc/opencode config is not valid JSON; refusing to install" >&2
elif sudo mkdir -p /etc/opencode && sudo install -m 0644 "$tmp" "$target"; then
    :
else
    echo "could not install $target (sudo unavailable?)" >&2
fi
