# Runbook: HighLatencyP95

**Alert:** `HighLatencyP95` (warning, p95 above 500 ms for 3 minutes)
**Impact:** slow responses, possible timeouts and 429s from the Nginx rate limit.

## 1. Confirm
- Grafana "Latency p50 / p95 / p99" and "Request rate by path": which path is slow?
- Loki (Explore): `{project="incidentops", service="app-blue"} | json | duration_ms > 1000`
- Nginx view: `{project="incidentops", service="nginx"} | json | req_time > 1`

## 2. Diagnose
- One endpoint slow, or everything? A single slow path that fills the worker threadpool slows even `/health`.
- Dependencies: PostgreSQL connections, Redis clients, host CPU and memory panels.
- Recent deploy or config change?

## 3. Mitigate
- Disable the offending feature or flag and redeploy (in the lab: `scripts/chaos.sh off`).
- Roll back the last release: `scripts/rollback.sh`.
- Add a rate limit or shorter timeout at Nginx for the slow path.

## 4. Prevent
- Timeouts on every outbound call, separate pools for slow work, load tests before release.
