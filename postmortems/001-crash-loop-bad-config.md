# Postmortem 001: Live app crash-looping after a bad configuration (drill)

- **Date:** 2026-12-16
- **Duration:** about 2 minutes from injection to rollback
- **Severity:** SEV-2 (simulated full outage)
- **Type:** planned incident drill (`scripts/chaos.sh crash`)

## Summary
A configuration flag that makes the app exit at startup was applied to the live colour. The container entered a restart loop, and users received 504 responses from Nginx. The `ServiceDown` alert fired and traffic was restored by rolling back to the other colour.

## Impact
All requests through the public entrypoint failed until rollback. The previous colour was still running healthy, so recovery needed one command.

## Timeline
- T+0     crash flag applied to the live colour (green); container recreated
- T+<100s entrypoint returns 504, container `restarts=10`, status `restarting`
- T+<100s `ServiceDown` (probe of /health through Nginx) is `firing`; `AppInstanceDown` pending
- T+<100s logs show `fatal: invalid configuration, required setting missing` (Loki: `{project="incidentops"} |= "fatal"`)
- T+~2min `scripts/rollback.sh` switches traffic to blue; `/health` returns 200 on version 0.4.1
- T+~2min `scripts/chaos.sh crash-fix` clears the flag and recreates the broken colour

## Root cause
The app validates configuration at startup and exits on invalid values. The invalid value reached the live colour because the drill bypassed the normal deploy path. The normal path (`deploy.sh`) would have caught it, since the smoke test runs before traffic is switched.

## What went well
- The alert fired and the log line made the cause obvious.
- Keeping the previous colour running made rollback a one-command, seconds-long action.
- The version was verified after rollback.

## What went poorly (found while running the drill)
- **Monitoring blind spot:** the first run produced no `ServiceDown` alert. Prometheus scraped only the blue colour, so a failure of the live green colour was invisible. Fixed by probing the public entrypoint with Blackbox exporter and scraping both colours.
- **First attempt did not crash:** the chaos script recreated the container without rebuilding the image, and it hid the build error by sending output to /dev/null. Fixed with `--build` and by failing loudly.

## Action items
| Action | Type | Status |
|---|---|---|
| Probe the public entrypoint, alert on `probe_success` | detect | done |
| Scrape both colours, alert on `AppInstanceDown` | detect | done |
| Chaos script fails loudly instead of hiding errors | prevent | done |
| Validate config in CI (container start check) | prevent | open |

Screenshots: (screenshot) targets DOWN, (screenshot) Loki fatal logs.
