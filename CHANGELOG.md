# Changelog

Notable changes to this repository. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
`ops-stack` has no numbered releases: entries are dated and match merged pull requests. Details of every change are
in `specs/<number>-*/`, decisions in [docs/adr/](docs/adr/).

## [Unreleased]

### Added

- App services in a Docker Compose file (#11, [ADR-0018](docs/adr/0018-app-services-in-compose.md)): an app's
  `docker-compose.yml` describes its services and Coolify knows only `web`. `app-template` ships a gateway (Caddy),
  `next`, a `worker` for background and scheduled jobs (pg-boss in the app's own database, with a process count set by
  variables) and `realtime` for WebSockets (socket.io, anonymous, same-origin only).
- Deploy placeholder page in English ("We're deploying a new version") that reloads itself when the app is back.
- Deploy placeholder on every app VPS: while an app's services are replaced, its address answers 503 with
  `Retry-After: 15` and `Cache-Control: no-store`, without the ops-stack machine.
- Queue statistics on the dashboard: `monitoring.pgboss_stats()` counts jobs per queue and state from the database,
  so they stay visible while the worker is stopped. New panels for jobs and realtime connections.
- HTTP traffic on the dashboard: request rate, 4xx and 5xx share, latency percentiles, top and slowest paths, top
  client addresses with country, and an access log panel. Traefik on every VPS exposes Prometheus metrics on
  `127.0.0.1` and writes a JSON access log; `baseline.yml` sets this through the Coolify API
  ([ADR-0015](docs/adr/0015-proxy-metrics-and-access-logs.md)).
- PostgreSQL on the dashboard: availability, connections, size, cache hit ratio, deadlocks, transactions, the most
  expensive statements (`pg_stat_statements`) and every statement over 500 ms. `app-db-monitor` prepares each app
  database ([ADR-0017](docs/adr/0017-postgres-monitoring.md)).
- Traces: apps from `app-template` send OpenTelemetry spans to Alloy on their VPS, which forwards them to Grafana
  Cloud (Tempo); the dashboard lists the slowest requests. Grafana Faro in the browser when `new-app.yml` gets
  `-e faro_url=...` ([ADR-0016](docs/adr/0016-traces-and-browser-telemetry.md)).
- Dashboard links to the app, its repository, CI, Coolify, Tempo, Frontend Observability and the providers; paths
  and client addresses in the tables open the matching access log entries.

### Changed

- `new-app.yml` creates apps as Docker Compose applications and switches an existing `Dockerfile` app to compose in
  place, keeping its database, variables and webhook. `APP_CONTRACT.md` describes a short deploy break instead of
  zero-downtime deploys.
- HTTP panels on the dashboard leave out WebSocket connections (status 101 and `/socket.io`).
- Everything specific to an installation (domain, GitHub owner, Grafana Cloud endpoints, bucket names) moved out of
  the repository into `ops-stack.yml`, `terraform/terraform.tfvars` and `terraform/backend.hcl`, all outside Git,
  with committed templates. The backup audit takes the bucket prefix from a secret and shows buckets by hash in
  CI logs.
- README and changelog in English, monthly costs in the README.
- MIT license, badges in the README.
- `CONTRIBUTING.md`; README sections on decisions and contributing.
- Directory notes are `NOTES.md`; editor and tool configuration directories are no longer tracked.
- Everything except the specs in English: `SETUP.md`, `APP_CONTRACT.md` and the directory notes. Docs no longer
  assume where `ops-stack` runs.

### Fixed

- Container log levels come from the line content (PostgreSQL, WAL-G, JSON `level`), not from the stream: PostgreSQL
  and WAL-G write to stderr, so nearly all database lines showed as `error` (#3,
  [ADR-0019](docs/adr/0019-container-log-level-from-content.md)). System logs are unchanged.
- The Backup panel shows only real status entries.

## 2026-12-13

### Added

- App database backups to Backblaze B2: continuous WAL archiving with WAL-G 3.0.9 (point-in-time recovery for 14 days)
  and a weekly `pg_dump` kept 12 months, all encrypted with a GPG key whose private part lives only in KeePassXC
  (#4, [ADR-0012](docs/adr/0012-app-database-backups-with-wal-g-on-b2.md),
  [ADR-0013](docs/adr/0013-one-gpg-key-pair-private-key-offline.md)).
- `app-backup` on every VPS: `status`, `list`, `restore '<time>'|latest`, `restore-dump`, `promote`, `discard`; an
  hourly timer.
- Terraform: a private bucket and a key without delete rights for every app; retention enforced by B2 lifecycle rules.
- Backup audit from outside (`.github/workflows/backup-audit.yml`, every 6 hours): with a list-only key it reports
  early hidden and overwritten files, changed retention rules and stale backups, independent of the VPS and of ops-stack.
- "Backup" panel in the Grafana dashboard.
- Recovery procedures in `SETUP.md`: wrong data, an old state, a lost VPS, a compromised VPS.
- README with architecture diagrams, this changelog and [ADRs](docs/adr/).

### Changed

- Terraform state moved from disk to a versioned B2 bucket, without a lock
  ([ADR-0011](docs/adr/0011-terraform-state-in-b2-without-lock.md), supersedes
  [ADR-0004](docs/adr/0004-terraform-state-on-the-operator-machine.md)).
- Apps connect to their database as a plain `app` role, not the superuser
  ([ADR-0014](docs/adr/0014-apps-use-a-plain-database-role.md)). `new-app.yml` creates the database with WAL archiving
  and refuses a database created without backups.

### Security

- Restores treat data from B2 as untrusted (the VPS key can write): the private key is only in the container that
  fetches and decrypts, never next to Postgres or `pg_restore`; the restored database starts without network, key or
  libraries from the backup's configuration; `pg_restore` runs as `app`; `promote` takes the configuration from the
  live database.
- `app-backup` superuser sessions turn event triggers off and search `pg_catalog` first.
- The `alloy` user on the VPS gets a fixed uid 64990, not Postgres's 999 inside its container.
- Backup buckets have `prevent_destroy`. Names from a bucket are filtered before they reach a terminal.
- "Compromised VPS" procedure in `SETUP.md`: rotate the key first, restore only on a new server and to a time
  before the compromise.

### Fixed

- `new-app.yml` redeploys an app whose last deployment is older than its database (a new `DATABASE_URL`), also after
  an interrupted run.
- `app-backup`: `restore`, `restore-dump`, `list` and `promote` work with the live database stopped; `restore latest`;
  refusal when the disk is too full; `status=fail reason=db|busy` instead of no entry; after `promote` the new
  timeline's history reaches B2.

## 2026-10-08

### Added

- Daily encrypted backup of the Coolify database (restic -> B2) and a one-command restore on a new machine
  (#12, [ADR-0010](docs/adr/0010-restic-backup-of-the-coolify-database.md)).
- `app-template`, the shared `app-ci.yml` and `new-app.yml`: repository, DNS, Coolify, webhook and first deploy in one
  command (#11, [ADR-0009](docs/adr/0009-shared-app-template-and-ci.md)).
- Shared VPS baseline in Ansible: Docker logging to journald, Grafana Alloy, the server entry in Coolify; logs and
  metrics in Grafana Cloud, one dashboard with an app picker (#10,
  [ADR-0007](docs/adr/0007-ansible-baseline-on-every-app-vps.md), [ADR-0008](docs/adr/0008-grafana-cloud-for-telemetry.md)).

### Fixed

- `new-app.yml` is safe when Coolify resources were deleted and created again.
- Alloy no longer ships the logs of the Coolify Sentinel container.

## 2026-08-03

### Added

- Coolify run with Docker Compose, ports on `127.0.0.1` only; a Cloudflare Tunnel lets through only the GitHub
  webhook path (#8,
  [ADR-0005](docs/adr/0005-local-coolify-with-webhook-only-tunnel.md)).
- Terraform: one Hetzner VPS per app, a default-deny firewall, SSH only from the operator's addresses, HTTP(S) only
  from Cloudflare (#6, [ADR-0003](docs/adr/0003-one-hetzner-vps-per-app.md),
  [ADR-0006](docs/adr/0006-layered-network-security.md)).

### Fixed

- Server type `cx22` -> `cx23`, as Hetzner's API names it (#7).
- The firewall is attached when the server is created (`firewall_ids`), with no window in which the VPS is open.

## 2026-06-15

### Added

- Project principles: three layers, and `ops-stack` never on the production critical path
  ([ADR-0002](docs/adr/0002-ops-stack-off-the-production-critical-path.md)).

[Unreleased]: https://github.com/rootsher/ops-stack/compare/main...HEAD
