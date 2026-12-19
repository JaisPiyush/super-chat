#!/usr/bin/env bash
# Creates a user on the local Synapse (open registration must be enabled).
# Usage: scripts/create-matrix-user.sh [username] [password]
#   username defaults to "admin" (= bridge admin in docker/mautrix-whatsapp/config.yaml)
#   password is prompted for if omitted.
set -euo pipefail

user="${1:-admin}"
pass="${2:-}"
server="${HOMESERVER_URL:-http://localhost:8008}"

if [ -z "$pass" ]; then
  read -r -s -p "Password for @${user}: " pass; echo
fi

body=$(printf '{"username":"%s","password":"%s","auth":{"type":"m.login.dummy"},"inhibit_login":true}' "$user" "$pass")
resp=$(curl -sS -X POST "$server/_matrix/client/v3/register" -H 'Content-Type: application/json' -d "$body")

case "$resp" in
  *'"user_id"'*) echo "Created: $(echo "$resp" | sed -E 's/.*"user_id": ?"([^"]+)".*/\1/')" ;;
  *) echo "Failed: $resp" >&2; exit 1 ;;
esac
