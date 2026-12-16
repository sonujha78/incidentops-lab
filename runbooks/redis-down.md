# Runbook: RedisDown

**Alert:** `RedisDown` (critical). `redis_up == 0` for 1 minute.
**Impact (after graceful-degradation fix):** cache lookups fail and the app falls back to PostgreSQL, so requests still succeed but are slower and the database takes more load. Before the fix, `/items/{id}` returned 500.

## 1. Confirm
- `docker compose ps redis` and `docker compose logs redis --tail 30`.
- Loki: `{project="incidentops"} |= "cache unavailable"` shows the app falling back.
- Metric `cache_errors_total` rising means fallback is in use.

## 2. Mitigate
- `docker compose start redis` (or `docker compose up -d redis`).
- Watch PostgreSQL connections and latency while the cache is cold.

## 3. Prevent
- Treat the cache as optional: short timeouts, catch errors, fall back to the source of truth.
- Alert on `cache_errors_total` as well as `redis_up`.
