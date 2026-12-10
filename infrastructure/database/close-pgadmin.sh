#!/usr/bin/env bash
set -euo pipefail
ALFRED_SSH_OPS_DIR="${ALFRED_SSH_OPS_DIR:-/Users/mikellopez/Documents/Codex/hetzner/script_incidencies/ops}"
source "$ALFRED_SSH_OPS_DIR/_ssh_env.sh"
ALFRED_PGADMIN_SOCKET="/tmp/alfred-pgadmin-$(id -u).sock"
if [[ "${ALFRED_PGADMIN_LOCAL_PORT:-5050}" != 5050 ]]; then
  ALFRED_PGADMIN_SOCKET="/tmp/alfred-pgadmin-$(id -u)-$ALFRED_PGADMIN_LOCAL_PORT.sock"
fi
ssh -S "$ALFRED_PGADMIN_SOCKET" -O exit -p "$H_PORT" "$H_USER@$H_URL"
