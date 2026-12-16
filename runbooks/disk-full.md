# Runbook: HostDiskHigh (disk above 80%)

**Alert:** `HostDiskHigh` (warning, root filesystem above 80% for 5 minutes).
**Impact:** at 100% PostgreSQL cannot write, backups fail, Loki and Prometheus stop ingesting and containers cannot start.

## 1. Confirm
- Grafana "Host memory used and root disk used".
- `make disk-report` (host usage, Docker usage, incidentops images and volumes, build cache).

## 2. Find the owner
- `docker system df`: images, containers, volumes and build cache, with how much is reclaimable.
- Growing volumes: backups, Loki data, Prometheus data (retention is 7 days).
- Old image versions pile up because every deploy builds a new tag.

## 3. Mitigate (safe order)
1. `make disk-cleanup`: removes unused incidentops images, dangling images and old build cache. Volumes are never touched.
2. Lower retention if needed (`RETENTION_DAYS` for backups, Loki `retention_period`, Prometheus `--storage.tsdb.retention.time`).
3. Only after checking what else shares the Docker host, consider broader cleanups. Never prune volumes without checking what they contain.

## 4. Prevent
- Alert at 80% leaves time to act (already in place).
- Keep only the last few image versions; send backups off the host.
- Put Docker's data directory on its own volume so a full data disk cannot take the OS down.
