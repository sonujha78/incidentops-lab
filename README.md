# incidentops-lab

[![CI](https://github.com/sonujha78/incidentops-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/sonujha78/incidentops-lab/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A production-style DevOps platform that runs on a single machine, with **no Kubernetes**.
It is built to be operated, not just deployed: zero-downtime releases with rollback, metrics, logs, alerts, backups with a tested restore, and a set of incident drills where I broke the system on purpose, debugged it from the dashboards, and wrote runbooks and postmortems.

> This is a self-built lab project. It is not a company production system, and the limitations are listed honestly at the end.

![Architecture](docs/architecture.png)

## Why I built this

Most DevOps tutorials stop at "it deploys". Real work is mostly what happens afterwards: a container crash-loops, memory climbs, a cache goes down, a database runs out of connections, a disk fills up. I wanted a project where I could trigger those failures, find the cause using the tools a team would have, fix it, and write down what I learned.

Kubernetes is left out on purpose. It needs far more CPU and RAM than a laptop should spend, and it would hide the fundamentals this project is about: health checks, rollouts, observability and incident response. All of these map directly to Kubernetes concepts.

## What it does

- **Service:** a small FastAPI app with PostgreSQL and Redis, with `/health`, `/ready`, `/metrics`, JSON logs and deliberately breakable endpoints.
- **Blue/green deploys:** a new version starts on the idle colour, is smoke-tested, and only then receives traffic. The previous colour keeps running, so rollback takes seconds.
- **Infrastructure as code:** Terraform (Docker provider) provisions the base stack.
- **CI:** tests, Dockerfile lint, secret scan, Terraform checks, image build, vulnerability scan, and publish to GHCR.
- **Observability:** Prometheus, Grafana, Loki, Grafana Alloy, Alertmanager, a synthetic probe and exporters. 14 alert rules, each linking to a runbook.
- **Backups:** scheduled `pg_dump`, retention, a backup-age alert and a script that restores the latest dump and compares row counts.
- **Incident drills:** six failures reproduced on demand, each with a postmortem.

## Architecture

```mermaid
flowchart LR
    U["User / curl"] --> N["Nginx<br/>rate limit + JSON logs"]

    subgraph APP["Blue / green application"]
        B["app-blue<br/>FastAPI"]
        G["app-green<br/>FastAPI"]
    end

    N -->|active colour| B
    N -.->|idle / rollback target| G
    B --> PG[("PostgreSQL 16")]
    G --> PG
    B --> R[("Redis 7<br/>optional cache")]
    G --> R
    BK["backup job<br/>pg_dump + metrics"] --> PG

    subgraph OBS["Observability"]
        P["Prometheus"]
        BB["Blackbox probe"]
        L["Loki"]
        A["Grafana Alloy"]
        GR["Grafana"]
        AM["Alertmanager"]
    end

    P -->|scrape| B
    P -->|scrape| G
    BB -->|probe /health via Nginx| N
    BB --> P
    A -->|container logs| L
    P --> GR
    L --> GR
    P -->|alert rules| AM
    AM --> D["Discord"]
```

### Delivery pipeline

```mermaid
flowchart LR
    PR["push / pull request"] --> T["Unit tests"]
    PR --> LN["Lint + secret scan"]
    PR --> TF["Terraform checks"]
    T --> BD["Build image"]
    LN --> BD
    TF --> BD
    BD --> S["Trivy scan<br/>fail on CRITICAL"]
    S -->|main branch only| P["Publish to GHCR"]
```

### How a deploy works

```mermaid
sequenceDiagram
    participant D as deploy.sh
    participant I as idle colour
    participant N as Nginx
    participant L as live colour
    D->>I: build and start new version
    D->>I: smoke test (/health and /ready)
    alt smoke test fails
        D-->>D: abort, live colour is never touched
    else smoke test passes
        D->>N: switch upstream and reload
        D->>N: verify the version through the entrypoint
        Note over L: kept running for instant rollback
    end
```

## Tech stack

| Area | Tools |
|---|---|
| Application | Python 3.12, FastAPI, PostgreSQL 16, Redis 7 |
| Containers | Docker, Docker Compose, multi-stage non-root images, healthchecks, read-only filesystems, dropped capabilities |
| Proxy | Nginx (unprivileged), rate limiting, DNS re-resolution |
| IaC | Terraform with the Docker provider |
| CI/CD | GitHub Actions, GHCR, shell-based blue/green deploy and rollback |
| Monitoring | Prometheus, Grafana, node-exporter, postgres-exporter, redis-exporter, nginx-exporter, Blackbox exporter |
| Logging | Loki, Grafana Alloy |
| Alerting | Prometheus rules, Alertmanager, Discord webhook |
| Security | Hadolint, Gitleaks, Trivy, TFLint, Dependabot, least-privilege database role |

## Alerts

| Alert | Meaning |
|---|---|
| `ServiceDown` | The synthetic probe of `/health` **through Nginx** fails, so users are affected |
| `AppInstanceDown` | One colour stopped answering scrapes |
| `NginxDown` | The proxy exporter cannot reach Nginx |
| `High5xxRate` | More than 5% of requests fail |
| `HighLatencyP95` | p95 latency above 500 ms |
| `AppMemoryHigh` | App memory above 150 MB (container limit is 256 MB) |
| `PostgresDown` | `pg_up` is not 1, or the metric is missing |
| `PostgresConnectionsHigh` | More than 70% of `max_connections` in use |
| `RedisDown` | Redis is unreachable |
| `CacheFallbackActive` | The app is serving from PostgreSQL because Redis is failing |
| `HostDiskHigh` | Root disk above 80% |
| `HostMemoryHigh` | Host memory above 90% |
| `BackupTooOld` | No successful backup in 26 hours |
| `BackupLastRunFailed` | The last `pg_dump` failed |

## Incident drills

`scripts/chaos.sh` reproduces each failure on demand. Every drill has a postmortem in [`postmortems/`](postmortems) and a runbook in [`runbooks/`](runbooks).

| Drill | Detected by | What I fixed or learned | Postmortem |
|---|---|---|---|
| Crash loop after a bad config | `ServiceDown`, logs | Monitoring only watched one colour, so the first run raised no alert. Now both colours are scraped and the public entrypoint is probed. | [001](postmortems/001-crash-loop-bad-config.md) |
| Memory leak and OOM | `AppMemoryHigh` | The OOM kill never happened at first because Docker allowed swap. Swap is disabled for determinism. | [002](postmortems/002-memory-leak-oom.md) |
| Slow requests | `HighLatencyP95` | Slow paths can starve a shared worker pool. | [003](postmortems/003-slow-requests-high-latency.md) |
| Nginx sends traffic to a stale IP | `ServiceDown` without `AppInstanceDown` | Nginx cached the upstream IP at startup. It now re-resolves names every 5 seconds. | [004](postmortems/004-nginx-stale-upstream-ip.md) |
| Redis outage | `RedisDown`, `CacheFallbackActive` | A cache was a hard dependency and returned 500. The app now falls back to PostgreSQL. | [005](postmortems/005-redis-outage-graceful-degradation.md) |
| PostgreSQL connections exhausted | `PostgresConnectionsHigh` | The app role is now limited and not a superuser, so admin access is never starved. | [006](postmortems/006-postgres-connection-exhaustion.md) |

A full-disk runbook is in [`runbooks/disk-full.md`](runbooks/disk-full.md). The `HostDiskHigh` alert fired for real on my machine during this project.

## Lessons learned (real problems I hit)

- **A tool silently did nothing.** One of my scripted edits did not apply. The deploy script's Nginx config test caught it and reverted. Lesson: scripted edits must assert their result.
- **Monitoring that depends on the failing thing.** When PostgreSQL filled up, its exporter also failed to connect, so the connection alert never fired. Alerts now use `absent()` for the "metric disappeared" case.
- **A blind spot in monitoring.** Only one colour was scraped, so a failure of the live colour could go unnoticed. A synthetic probe of the public entrypoint fixed it.
- **Do not hide errors.** My chaos script sent build output to `/dev/null` and failed silently. Scripts now fail loudly and force plain build progress when there is no terminal.
- **cAdvisor and Docker 29.** Container names and Compose labels were missing from the metrics because of an incompatibility with the containerd image store. I replaced container metrics with the app's own process metrics instead of fighting the tool.
- **CI supply chain.** The Trivy GitHub Action was compromised in March 2026. I pin it to a known-safe release and run the other scanners as pinned container images rather than third-party actions.
- **Superuser everywhere.** The app, exporter and admin all used the same superuser, so a runaway client could lock me out of my own database. The app now uses a limited role with a connection cap.

## Quick start

Requirements: Docker with Compose v2, `make`, Python 3.12+ for the tests, and optionally Terraform.

```bash
git clone https://github.com/sonujha78/incidentops-lab.git
cd incidentops-lab

cp deploy/.env.example deploy/.env      # change every password in this file
# optional: put a Discord webhook URL in monitoring/alertmanager/discord_webhook.secret

make up                                  # start everything and create the app database role
curl localhost:8080/health

make deploy VERSION=0.2.0                # blue/green deploy with smoke test
make rollback                            # instant rollback to the other colour
make restore-test                        # restore the newest backup into a scratch database
```

Grafana runs on `http://localhost:3000`, Prometheus on `http://localhost:9090` and Alertmanager on `http://localhost:9093`. They are bound to `127.0.0.1` only.

Run an incident drill:

```bash
./scripts/chaos.sh on
./scripts/chaos.sh crash        # also: leak, slow, stale-ip, redis-down, db-hog
./scripts/chaos.sh reset
```

## Repository layout

```
app/            FastAPI service, tests, Dockerfile
deploy/         Compose files, Nginx config, blue/green state
terraform/      Docker-provider Terraform for the base stack
monitoring/     Prometheus rules, Alertmanager, Grafana dashboards, Loki, Alloy
scripts/        deploy, rollback, switch, backup, restore-test, chaos, disk tools
runbooks/       one runbook per alert or incident type
postmortems/    blameless reviews of the drills
.github/        CI workflow and Dependabot config
```

## Security notes

- The app and Nginx containers run as non-root with a read-only filesystem, dropped capabilities and `no-new-privileges`. The database, Redis and monitoring containers use their upstream images with memory limits.
- Secrets are never committed: `.env`, `terraform.tfvars`, the Discord webhook and the generated Alertmanager config are all git-ignored. Gitleaks scans the full history in CI.
- Monitoring ports are bound to `127.0.0.1`.
- The application connects as a limited database role. The superuser is reserved for admin tasks, the exporter and backups.

## Limitations and next steps

This is a lab on one machine. Things a real team would do differently:

- Single host, so no high availability. Backups are stored on the same host; a real setup sends them to separate storage such as S3.
- No TLS termination, no authentication on Grafana beyond the admin password, and secrets live in a `.env` file instead of a secrets manager.
- Terraform provisions a parallel copy of the base stack (without monitoring) and keeps state locally. A team would use remote state with locking.
- `max_connections=50` is a lab setting chosen so the connection drill is quick. It is not a recommendation.
- Dependabot pull requests are not merged automatically; major version jumps need testing first.
- Next steps: GitOps-style deploys from CI, a connection pooler such as PgBouncer, tracing, and SLO-based alerting.

## License

MIT, see [LICENSE](LICENSE).
