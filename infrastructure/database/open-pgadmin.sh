#!/usr/bin/env bash
set -euo pipefail

ALFRED_SSH_OPS_DIR="${ALFRED_SSH_OPS_DIR:-/Users/mikellopez/Documents/Codex/hetzner/script_incidencies/ops}"
source "$ALFRED_SSH_OPS_DIR/_ssh_env.sh"
export ALFRED_PGADMIN_LOCAL_PORT="${ALFRED_PGADMIN_LOCAL_PORT:-5050}"
export ALFRED_PGADMIN_SOCKET="/tmp/alfred-pgadmin-$(id -u).sock"
if [[ "$ALFRED_PGADMIN_LOCAL_PORT" != 5050 ]]; then
  export ALFRED_PGADMIN_SOCKET="/tmp/alfred-pgadmin-$(id -u)-$ALFRED_PGADMIN_LOCAL_PORT.sock"
fi

if ssh -S "$ALFRED_PGADMIN_SOCKET" -O check -p "$H_PORT" "$H_USER@$H_URL" 2>/dev/null; then
  printf 'Existing pgAdmin tunnel: http://127.0.0.1:%s\n' "$ALFRED_PGADMIN_LOCAL_PORT"
  exit 0
fi

printf 'Keep this connection window open while using pgAdmin.\n'
printf 'Open pgAdmin: http://127.0.0.1:%s\n' "$ALFRED_PGADMIN_LOCAL_PORT"
printf 'Login: admin@alfred.iernestlluch.info\n'

expect <<'EXP'
set timeout -1
log_user 1
spawn ssh -NT -M -S $env(ALFRED_PGADMIN_SOCKET) \
  -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
  -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/tmp/hetzner_known_hosts \
  -L 127.0.0.1:$env(ALFRED_PGADMIN_LOCAL_PORT):127.0.0.1:5050 \
  -p $env(H_PORT) $env(H_USER)@$env(H_URL)
expect {
  -re "(?i)password.*:" { send "$env(H_PASS)\r"; exp_continue }
  eof
}
catch wait result
exit [lindex $result 3]
EXP
