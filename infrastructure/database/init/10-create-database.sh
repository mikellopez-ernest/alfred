#!/usr/bin/env bash
set -euo pipefail

# Values stay out of command arguments and logs; psql reads them with \getenv.
ALFRED_ADMIN_PASSWORD="$(cat /run/secrets/admin_password)"
ALFRED_APP_PASSWORD="$(cat /run/secrets/app_password)"
ALFRED_VIEWER_PASSWORD="$(cat /run/secrets/viewer_password)"
: "${ALFRED_ADMIN_PASSWORD:?Missing database administrator password}"
: "${ALFRED_APP_PASSWORD:?Missing application password}"
: "${ALFRED_VIEWER_PASSWORD:?Missing read-only password}"
export ALFRED_ADMIN_PASSWORD ALFRED_APP_PASSWORD ALFRED_VIEWER_PASSWORD

psql -X --set ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  --file /opt/alfred/bootstrap/00-database-and-roles.sql

args=(--file /opt/alfred/bootstrap/10-extensions-and-owner.sql)
for file in /opt/alfred/schema/*.sql; do
  args+=(--file "$file")
done
args+=(--file /opt/alfred/bootstrap/90-privileges.sql)

# The business schema, seed registry, validation, and grants commit together.
psql -X --set ON_ERROR_STOP=1 --single-transaction --username "$POSTGRES_USER" \
  --dbname alfred "${args[@]}"

unset ALFRED_ADMIN_PASSWORD ALFRED_APP_PASSWORD ALFRED_VIEWER_PASSWORD
touch "$PGDATA/.alfred-bootstrap-complete"
