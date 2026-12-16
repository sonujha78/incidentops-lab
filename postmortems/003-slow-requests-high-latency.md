# Postmortem 003: Slow requests raising p95 latency (drill)

- **Date:** 2026-12-16
- **Duration:** 5 minutes of load, then mitigation
- **Severity:** SEV-3 (simulated degradation)
- **Type:** planned incident drill (`scripts/chaos.sh slow 300`)

## Summary
For 5 minutes, 45 parallel requests to an endpoint that sleeps 3 seconds were sent through Nginx. p95 latency rose above 500 ms and `HighLatencyP95` went from pending to firing. The slow endpoint was disabled through its feature flag.

## Timeline
- T+0      slow load starts (45 parallel, 3 s each, 300 s)
- T+~3min  `HighLatencyP95` pending, then firing (p95 above 500 ms for 3 minutes)
- T+5min   load ends; `chaos.sh off` disables the endpoint (returns 404)

## Root cause
A slow code path held request workers for seconds. Because the app serves requests from a bounded worker pool, enough slow requests can delay unrelated endpoints too.

## Open question to confirm from the Grafana screenshot
Did `/health` latency rise as well, or only `/chaos/slow`? If other endpoints slowed, the shared worker pool is the cause and the fix is a separate pool or async handling for slow work.

## What went well
- The alert fired and the Latency and Request-rate panels pointed at the slow path.
- Loki query `duration_ms > 1000` listed the slow requests.
- Disabling the endpoint through a flag restored normal latency without a deploy.

## Action items
| Action | Type | Status |
|---|---|---|
| Timeouts on all outbound calls; separate pool for slow work | prevent | open |
| Per-path latency panel | detect | open |
| Nginx timeout and rate limit for known slow paths | mitigate | open |

Screenshots: (screenshot) p95 latency rising, (screenshot) HighLatencyP95 firing.
