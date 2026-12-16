# Postmortem 006: PostgreSQL connections exhausted by a runaway client (drill)

- **Date:** 2026-12-16
- **Type:** planned drill (`scripts/chaos.sh db-hog`), run three times
- **Severity:** SEV-2 (simulated: every database-backed request failed)

## Summary
A runaway client held every connection its role was allowed. Requests that need the database returned 500 and `/ready` returned 503. The drill was run three times, and the first two runs exposed design problems that the third run proves are fixed.

## Run 1: everything shared one superuser
- The app, the exporter and the admin all used the same superuser. The hog took the connections, including the ones PostgreSQL keeps reserved for superusers.
- Every request returned 500 and I could not get into the database myself (`psql: FATAL: sorry, too many clients already`), so I could not even see who was holding the connections.
- `PostgresConnectionsHigh` never fired. The postgres-exporter also could not connect (`pg_up` dropped to 0 at four points and the series had gaps: 108 samples instead of about 120 in 30 minutes), and the rule needed `for: 2m` while only about 30 seconds of data showed 50 of 50 connections.

## Run 2: invalid test
The new version was never deployed (the deploy step failed silently without a terminal), so the app was still connecting as the old superuser. 28 of 30 requests returned 200 because the hog was capped at 40 of 50 connections and the app used the remaining slots. The result was recorded as invalid and not used as proof.

## Run 3: after the fixes (all 30 requests verified)
- Both colours confirmed to connect as `app_rw`.
- 30 of 30 requests returned 500 and `/ready` returned 503, which is the correct signal that the app cannot reach the database.
- The admin could still connect. `pg_stat_activity` showed `app_rw` holding 40 sessions and the admin role 2.
- `PostgresConnectionsHigh` was firing.
- After the hog was removed, `app_rw` had 0 sessions within 12 seconds, with no manual kill. The next request returned 200 and `/ready` returned 200.

## Root cause
No separation between the application's database identity and the admin's, and no cap on how many connections the application could take. A single misbehaving client could use all of them, including the slots reserved for administration, and the monitoring depended on the same database.

## Fix
- Dedicated role `app_rw`: not a superuser, `CONNECTION LIMIT 40` (of `max_connections=50`), created by `scripts/db-setup.sh`.
- `client_connection_check_interval=5s` so PostgreSQL cancels a query soon after its client disconnects.
- `idle_in_transaction_session_timeout=30s`.
- `PostgresDown` now uses `absent(pg_up == 1)`, so a database too full to answer the exporter still raises an alert.
- `PostgresConnectionsHigh` fires above 70% of `max_connections` for 1 minute.
- The app no longer creates its table on every request, because the limited role has no `CREATE` privilege.

## What went well
- The ratio-based alert fired as soon as the data existed.
- Admin access stayed available, so diagnosis was possible.
- Recovery needed only removing the client.

## What went poorly
- Two of the three runs were not valid proof. Run 1 exposed the design flaw; run 2 was invalid because of a silent deploy failure. Always confirm which version is actually live before trusting a test.
- The first alert design was not tested against its own failure mode (monitoring that depends on the failing database).

## Action items
| Action | Type | Status |
|---|---|---|
| Limited application role with connection cap | prevent | done |
| Server-side check for disconnected clients | mitigate | done |
| `absent()` alert for a missing exporter metric | detect | done |
| Connection pooler (PgBouncer) in front of PostgreSQL | prevent | open |
