# Runbook: ServiceDown / NginxDown

**Alert:** `ServiceDown` (critical), `NginxDown` (critical)
**Impact:** users get 502/503 or no response.

## 1. Confirm
- Grafana "Scrape targets up": which job is DOWN?
- `scripts/chaos.sh status` (live colour and container states)
- `curl -s localhost:8080/health`

## 2. Diagnose
- Restart loop? `docker inspect -f '{{.RestartCount}} {{.State.Status}}' incidentops-app-<colour>-1`
- Logs: `docker compose logs app-<colour> --tail 50`, or in Grafana Explore (Loki): `{project="incidentops", service="app-blue"} |= "fatal"`
- OOM? `docker events --since 15m --until $(date +%s) --filter event=oom`
- Dependencies? `pg_up` and `redis_up` panels.

## 3. Mitigate (stop the bleeding first)
- Other colour healthy: `scripts/rollback.sh`. Traffic moves in seconds and the version is verified.
- Then repair the broken colour and redeploy with `scripts/deploy.sh <version>`.

## 4. Prevent
- Config validation at startup plus a CI smoke test.
- Smoke test before switching traffic (already in `deploy.sh`).
- Keep the previous colour running after a deploy.

## Symptoms you may see
- **502 Bad Gateway:** Nginx cannot connect to the app (connection refused). Often a crash loop or a stale upstream IP after a restart.
- **504 Gateway Timeout:** the connection attempt timed out. Seen while a container is restarting.
- `AppInstanceDown` (warning) means one colour is down. If it is the idle colour, rollback is not available until it is repaired.
- `ServiceDown` (critical) is based on a probe of `/health` through Nginx, so it fires only when users are affected.
