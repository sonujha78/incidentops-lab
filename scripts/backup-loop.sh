#!/bin/sh
# Runs inside the backup container: periodic pg_dump + retention + metrics.
set -eu
INTERVAL="${BACKUP_INTERVAL_SECONDS:-86400}"
KEEP_DAYS="${RETENTION_DAYS:-7}"
mkdir -p /backups /textfiles

write_metrics() {
  last_ts=0; last_size=0
  if [ -f /backups/.last_success ]; then
    read -r last_ts last_size < /backups/.last_success
  fi
  cat > /textfiles/backup.prom.tmp <<METRICS
# HELP backup_last_success_timestamp_seconds Unix time of the last successful backup
# TYPE backup_last_success_timestamp_seconds gauge
backup_last_success_timestamp_seconds ${last_ts}
# HELP backup_last_size_bytes Size of the last successful backup
# TYPE backup_last_size_bytes gauge
backup_last_size_bytes ${last_size}
# HELP backup_last_run_success 1 if the most recent backup run succeeded
# TYPE backup_last_run_success gauge
backup_last_run_success ${1}
METRICS
  mv /textfiles/backup.prom.tmp /textfiles/backup.prom
}

while true; do
  ts="$(date +%Y%m%d-%H%M%S)"
  out="/backups/${PGDATABASE}-${ts}.dump"
  if pg_dump -Fc -f "${out}.tmp"; then
    mv "${out}.tmp" "$out"
    size="$(wc -c < "$out")"
    echo "$(date +%s) ${size}" > /backups/.last_success
    write_metrics 1
    echo "backup ok: $out (${size} bytes)"
  else
    rm -f "${out}.tmp"
    write_metrics 0
    echo "backup FAILED at ${ts}" >&2
  fi
  find /backups -name '*.dump' -mtime +"$KEEP_DAYS" -delete
  sleep "$INTERVAL"
done
