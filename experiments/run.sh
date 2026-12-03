#!/usr/bin/env bash
# Run one experiment file on a throwaway copy, as the superuser, with the
# _idx guard (00_guard_throwaway.sql) always sent first.
#   bash experiments/run.sh clinical_1x_idx experiments/02_index_camp.sql
set -euo pipefail
DB="${1:?database (must end in _idx)}"; FILE="${2:?experiment .sql file}"
DIR="$(cd "$(dirname "$0")" && pwd)"
cat "$DIR/00_guard_throwaway.sql" "$FILE" |
  docker exec -i healthtech-db sh -c 'psql -X -U "$POSTGRES_USER" -v ON_ERROR_STOP=1 -d "$0"' "$DB"
