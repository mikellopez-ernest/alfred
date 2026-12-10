#!/usr/bin/env bash
set -euo pipefail

ALFRED_SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALFRED_SSH_OPS_DIR="${ALFRED_SSH_OPS_DIR:-/Users/mikellopez/Documents/Codex/hetzner/script_incidencies/ops}"
source "$ALFRED_SSH_OPS_DIR/_ssh_env.sh"

export ALFRED_SOURCE_DIR
export ALFRED_REMOTE_STAGE="/home/super/stacks/alfred-staging-$(date -u +%Y%m%dT%H%M%SZ)"

"$ALFRED_SSH_OPS_DIR/remote_exec.sh" "mkdir '$ALFRED_REMOTE_STAGE'"

expect <<'EXP'
set timeout 120
log_user 1
spawn scp -r -P $env(H_PORT) -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/tmp/hetzner_known_hosts \
  $env(ALFRED_SOURCE_DIR)/site \
  $env(ALFRED_SOURCE_DIR)/docker-compose.yml \
  $env(ALFRED_SOURCE_DIR)/../caddy/alfred.caddy \
  $env(ALFRED_SOURCE_DIR)/activate.py \
  $env(H_USER)@$env(H_URL):$env(ALFRED_REMOTE_STAGE)/
expect {
  -re "(?i)password.*:" { send "$env(H_PASS)\r"; exp_continue }
  eof
}
catch wait result
exit [lindex $result 3]
EXP

"$ALFRED_SSH_OPS_DIR/remote_exec.sh" "python3 '$ALFRED_REMOTE_STAGE/activate.py'"
