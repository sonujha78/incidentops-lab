# Postmortem 005: Redis outage took down a cached endpoint (drill)

- **Date:** 2026-12-16
- **Type:** planned drill (`scripts/chaos.sh redis-down`), run before and after the fix

## Summary
Redis is only a cache, yet when it stopped, `/items/{id}` returned HTTP 500 for every request. After the fix the same outage returns HTTP 200 with data read from PostgreSQL.

## Before the fix
- Redis stopped; `GET /items/1` returned 500.
- After 70 seconds `RedisDown` was pending (the rule waits 1 minute).

## After the fix (version 0.5.0)
- Redis stopped; `GET /items/1` returned 200 with `{"cached": false}` and the correct name.
- `RedisDown` and the new `CacheFallbackActive` alert were both firing, which is correct: the system is degraded but serving users.
- Logs showed: `cache unavailable, falling back to database` with `Temporary failure in name resolution` for `redis:6379`.

## Root cause
The code treated the cache as a hard dependency: any Redis error became an unhandled exception.

## Fix
Cache calls use a 1 second timeout, errors are caught and counted (`cache_errors_total`), and the request falls back to the database. A unit test covers the fallback.

## What went well
- The new alert separates "Redis is down" (cause) from "app is falling back" (impact).
- The drill proved the fix with the same steps that exposed the bug.

## What went poorly
- The first retest was invalid because the new version never went live (the Nginx config edit had failed, see postmortem 004). Verify which version is live before trusting a retest.
- With Redis gone, every request goes to PostgreSQL, so database load and latency rise. This is not yet load tested.

## Action items
| Action | Type | Status |
|---|---|---|
| Graceful fallback and `cache_errors_total` | prevent | done |
| Alert `CacheFallbackActive` | detect | done |
| Load test the fallback path | prevent | open |
