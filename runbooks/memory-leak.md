# Runbook: AppMemoryHigh (memory leak / OOM)

**Alert:** `AppMemoryHigh` (warning, app RSS above 150 MB, container limit 256 MB)
**Impact:** the container will be OOM-killed near 256 MB, causing a brief outage and a restart loop if the leak is fast.

## 1. Confirm
- Grafana "Memory (MB): app RSS and Redis": a steadily climbing line, then a sudden drop (OOM restart).
- `docker stats --no-stream`
- Restarts: `docker inspect -f '{{.RestartCount}}' incidentops-app-<colour>-1`
- OOM events: `docker events --since 15m --until $(date +%s) --filter event=oom`

## 2. Mitigate
- Buy time with a fresh instance: `scripts/deploy.sh <same-version>` (new idle colour starts at low memory, traffic switches, the leaky one is stopped).
- If the leak came with a release: `scripts/rollback.sh` or deploy the previous version.
- After an OOM, if `/health` returns 502, reload Nginx (stale upstream IP): `docker compose exec nginx nginx -s reload`.

## 3. Root cause
- Compare the memory slope before and after the last deploy.
- Look for unbounded caches, global lists and unclosed connections in the changed code.

## 4. Prevent
- Container memory limits (set) and an alert below the limit (set).
- Load test long-running behaviour before release.
