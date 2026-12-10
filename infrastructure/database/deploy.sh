#!/usr/bin/env bash
set -euo pipefail

ALFRED_DATABASE_SOURCE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALFRED_SSH_OPS_DIR="${ALFRED_SSH_OPS_DIR:-/Users/mikellopez/Documents/Codex/hetzner/script_incidencies/ops}"
source "$ALFRED_SSH_OPS_DIR/_ssh_env.sh"
python3 "$ALFRED_DATABASE_SOURCE/prepare-schema.py"
bash -n "$ALFRED_DATABASE_SOURCE/init/10-create-database.sh"
docker compose -f "$ALFRED_DATABASE_SOURCE/docker-compose.yml" config --quiet

export ALFRED_DATABASE_SOURCE
export ALFRED_DATABASE_STAGE="/home/super/stacks/alfred-database-staging-$(date -u +%Y%m%dT%H%M%SZ)"
"$ALFRED_SSH_OPS_DIR/remote_exec.sh" "mkdir '$ALFRED_DATABASE_STAGE'"

expect <<'EXP'
set timeout 120
log_user 1
set paths [list]
foreach name {bootstrap init pgadmin schema docker-compose.yml schema-manifest.json create-secrets.py test-bootstrap.py activate.py verify.py backup.py deploy.sh prepare-schema.py open-pgadmin.sh close-pgadmin.sh fetch-credentials.sh Open-pgAdmin.command README.md deployment-record.md .gitignore} {
    lappend paths "$env(ALFRED_DATABASE_SOURCE)/$name"
}
spawn scp -r -P $env(H_PORT) -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/tmp/hetzner_known_hosts \
  {*}$paths $env(H_USER)@$env(H_URL):$env(ALFRED_DATABASE_STAGE)/
expect {
  -re "(?i)password.*:" { send "$env(H_PASS)\r"; exp_continue }
  eof
}
catch wait result
exit [lindex $result 3]
EXP

"$ALFRED_SSH_OPS_DIR/remote_exec.sh" "python3 '$ALFRED_DATABASE_STAGE/test-bootstrap.py' && python3 '$ALFRED_DATABASE_STAGE/activate.py'"
