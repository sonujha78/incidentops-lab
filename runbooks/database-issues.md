# Runbook: PostgreSQL connection exhaustion

**Alerts:** `PostgresConnectionsHigh` (warning, above 80% of `max_connections`), `PostgresDown`.
**Symptoms:** HTTP 500 on endpoints that hit the database, `/ready` returns 503, logs contain `sorry, too many clients already`.

## 1. Confirm
- Grafana panel "PostgreSQL connections": a flat line at the limit.
- `docker compose exec db psql -U $POSTGRES_USER -d $POSTGRES_DB -tAc "show max_connections"`
- Who holds them:
  `docker compose exec db psql -U $POSTGRES_USER -d $POSTGRES_DB -c "select client_addr, state, left(query,40) q, count(*) from pg_stat_activity group by 1,2,3 order by 4 desc"`
  A single client address with one repeated query and many `active` or `idle` sessions is the culprit.

## 2. Mitigate
- Find the owner of that address (`docker inspect` / compose service) and stop or fix it.
- If it must be cleared now:
  `select pg_terminate_backend(pid) from pg_stat_activity where pid <> pg_backend_pid() and query like '<the repeated query>%';`
- Confirm connections drop and `/ready` returns 200.

## 3. Prevent
- Connection pool with a hard cap per service.
- Per-role `CONNECTION LIMIT`, `idle_in_transaction_session_timeout` and `statement_timeout`.
- Alert at 80% so there is time to act before 100%.

## Design notes from the drill (postmortem 006)
- The application connects as `app_rw` (no superuser, `CONNECTION LIMIT 40`). Admin, exporter and backup use the superuser, so 10 of 50 slots stay available even when the app role is exhausted.
- `client_connection_check_interval=5000` lets PostgreSQL cancel a running query soon after its client disconnects.
- `PostgresDown` uses `absent(pg_up == 1)` so a database that is too full to answer the exporter still raises an alert.
