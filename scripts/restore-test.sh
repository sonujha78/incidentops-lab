#!/usr/bin/env bash
# Restores the newest backup into a throwaway database and compares row counts.
set -euo pipefail
cd "$(dirname "$0")/../deploy"

docker compose exec -T backup sh -eu <<'INNER'
LATEST="$(ls -1t /backups/*.dump | head -1)"
echo ">> restoring $LATEST into restore_test"
psql -d postgres -qc "DROP DATABASE IF EXISTS restore_test"
createdb restore_test
pg_restore -d restore_test --no-owner "$LATEST"
SRC="$(psql -d "$PGDATABASE" -tAc 'SELECT count(*) FROM items')"
DST="$(psql -d restore_test -tAc 'SELECT count(*) FROM items')"
psql -d postgres -qc "DROP DATABASE restore_test"
echo ">> rows in live db: $SRC | rows in restored db: $DST"
if [ "$DST" -ge 1 ] && [ "$DST" -le "$SRC" ]; then
  echo ">> RESTORE TEST PASSED"
else
  echo "!! RESTORE TEST FAILED" >&2; exit 1
fi
INNER
