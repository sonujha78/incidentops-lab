# Postmortem 002: Memory leak leading to OOM kill (drill)

- **Date:** 2026-12-16
- **Duration:** about 5 minutes from first leak to container restart
- **Severity:** SEV-3 (simulated)
- **Type:** planned incident drill (`scripts/chaos.sh leak`)

## Summary
The app was made to leak 5 MB every 5 seconds. Memory climbed until the 256 MB container limit was hit, the kernel OOM-killed the process and Docker restarted it. `AppMemoryHigh` fired well before the kill.

## Timeline
- T+0      leak starts (5 MB per 5 s)
- T+~150s  app memory passes 150 MB; after 1 minute `AppMemoryHigh` fires
- T+~215s  after about 210 MB leaked the container is OOM-killed (`OOM incidentops-app-green-1`, 10:37:53 UTC)
- T+~215s  container restarts (`restarts=1`); memory graph drops back to baseline

## Root cause
Unbounded growth of a process-global list, simulated by the leak endpoint. The container memory limit contained the damage to one container instead of the whole host.

## What went well
- The early-warning alert (150 MB) fired before the OOM kill (256 MB).
- The memory limit protected the rest of the host.
- Docker restarted the container automatically.

## What went poorly (found while running the drill)
- **No OOM on the first attempt:** the app reached 275 MB with `restarts=0` because Docker allowed swap by default, so the limit did not kill the process. Fixed with `memswap_limit: 256m` (swap disabled) so behaviour is deterministic.
- After an OOM restart the Nginx entrypoint can keep sending traffic to the old container IP (see drill: stale upstream).

## Action items
| Action | Type | Status |
|---|---|---|
| Alert at 150 MB, below the 256 MB limit | detect | done |
| Disable swap for app containers (`memswap_limit`) | prevent | done |
| Nginx re-resolves upstream DNS after restarts | mitigate | open (next drill) |
| Load test long-running memory before release | prevent | open |

Screenshots: (screenshot) memory graph rising then dropping, (screenshot) AppMemoryHigh firing.
