#!/usr/bin/env bash
set -euo pipefail
ALFRED_DATABASE_SOURCE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALFRED_PGADMIN_URL="http://127.0.0.1:${ALFRED_PGADMIN_LOCAL_PORT:-5050}"
(
  for attempt in {1..30}; do
    if curl --fail --silent --max-time 1 "$ALFRED_PGADMIN_URL/misc/ping" >/dev/null; then
      open "$ALFRED_PGADMIN_URL"
      exit 0
    fi
    sleep 1
  done
) &
bash "$ALFRED_DATABASE_SOURCE/open-pgadmin.sh"
