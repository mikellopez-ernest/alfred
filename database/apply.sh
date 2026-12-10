#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v psql >/dev/null 2>&1; then
  echo "PostgreSQL client 'psql' is required." >&2
  exit 1
fi

if [[ -n "${DATABASE_URL:-}" ]]; then
  psql_target=("${DATABASE_URL}")
else
  psql_target=()
fi

mapfile_cmd='mapfile'
if ! command -v "$mapfile_cmd" >/dev/null 2>&1; then
  files=()
  while IFS= read -r file; do files+=("$file"); done < <(find "$script_dir/sql" -maxdepth 1 -type f -name '*.sql' | sort)
else
  mapfile -t files < <(find "$script_dir/sql" -maxdepth 1 -type f -name '*.sql' | sort)
fi

if [[ ${#files[@]} -eq 0 ]]; then
  echo "No SQL files found in $script_dir/sql" >&2
  exit 1
fi

args=(--set ON_ERROR_STOP=1 --single-transaction)
if [[ ${#psql_target[@]} -gt 0 ]]; then args+=("${psql_target[@]}"); fi

for file in "${files[@]}"; do
  args+=(--file "$file")
done

psql "${args[@]}"
