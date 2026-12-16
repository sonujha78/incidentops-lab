# Postmortem 004: Nginx sending traffic to a stale upstream IP (drill)

- **Date:** 2026-12-16
- **Duration:** about 75 seconds until `ServiceDown` fired; resolved by an Nginx reload
- **Severity:** SEV-2 (simulated full outage with a healthy app)
- **Type:** planned drill (`scripts/chaos.sh stale-ip`); first seen by accident during the Alertmanager test

## Summary
The live app container was moved from `172.22.0.17` to `172.22.0.250` (the same effect as a restart that receives a new IP). Nginx kept sending traffic to the old address and every request returned 504 after a 3 second timeout. The app itself was healthy the whole time.

## Impact
100% of requests through the public entrypoint failed (5 of 5 test requests returned 504, each after about 3 seconds).

## Timeline
- T+0     app container IP changed from 172.22.0.17 to 172.22.0.250
- T+5s    five test requests all return 504
- T+~75s  `ServiceDown` (probe through Nginx) is firing; `AppInstanceDown` does NOT fire, which points to the entrypoint and not the app
- T+~80s  Nginx log shows `upstream timed out (110) while connecting to upstream ... 172.22.0.17:8000`; `docker inspect` shows the app at 172.22.0.250
- T+~110s `nginx -s reload` returns the entrypoint to 200
- later   permanent fix deployed; drill repeated with an IP change from .250 to .249 and 15 of 15 requests returned 200

## Root cause
Nginx resolves `server app-blue:8000` inside an `upstream` block once at startup and caches the IP. A container restart can assign a new IP, and Nginx never looks the name up again.

## Fix
Use Docker's DNS resolver (`resolver 127.0.0.11 valid=5s`) and a variable in `proxy_pass`, so the name is re-resolved every few seconds. `switch.sh` now writes `set $app_backend "app-<colour>:8000";`.

## What went well
- Comparing `ServiceDown` firing against `AppInstanceDown` not firing narrowed the problem to Nginx within a minute.
- The Nginx JSON log showed the exact stale IP.

## What went poorly
- The bug was first hit unintentionally (a 502 flood after restarting the app) and a runbook only existed afterwards.
- My automated edit of `switch.sh` silently did nothing. The first deploy after the Nginx change failed at the Nginx config test and was reverted, and `rollback.sh` reported failure. The safety checks caught it, but the edit should have been verified with an assertion.
- Right after an Nginx reload, old workers can answer for a moment, so a version check right after a switch can show the previous version.

## Action items
| Action | Type | Status |
|---|---|---|
| Re-resolve upstream DNS in Nginx | prevent | done |
| Runbook `nginx-stale-upstream.md` | mitigate | done |
| Scripted edits must assert their result | prevent | open |
| Wait for the expected version after a switch (done in rollback.sh) | detect | done |

Screenshots: (screenshot) Nginx log with old IP vs docker inspect.
