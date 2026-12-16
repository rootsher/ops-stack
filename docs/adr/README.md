# Architecture Decision Records

Format and rules: [ADR-0001](0001-record-architecture-decisions.md). New record: next number,
`NNNN-short-title.md`, status *Accepted*; a replaced decision gets *Superseded by ADR-NNNN*.

| # | Decision | Date | Status |
|---|---|---|---|
| [0001](0001-record-architecture-decisions.md) | Record architecture decisions | 2026-12-13 | Accepted |
| [0002](0002-ops-stack-off-the-production-critical-path.md) | ops-stack stays off the production critical path | 2026-06-15 | Accepted |
| [0003](0003-one-hetzner-vps-per-app.md) | One Hetzner Cloud VPS per app, provisioned by Terraform | 2026-08-03 | Accepted |
| [0004](0004-terraform-state-on-the-operator-machine.md) | Terraform state on the operator's machine | 2026-08-03 | Superseded by ADR-0011 |
| [0005](0005-local-coolify-with-webhook-only-tunnel.md) | Local Coolify as the single deploy orchestrator, webhooks through a Cloudflare Tunnel | 2026-08-03 | Accepted |
| [0006](0006-layered-network-security.md) | Layered network security: Hetzner Cloud Firewall plus Cloudflare-only HTTP | 2026-08-03 | Accepted |
| [0007](0007-ansible-baseline-on-every-app-vps.md) | Ansible baseline on every app VPS | 2026-08-03 | Accepted |
| [0008](0008-grafana-cloud-for-telemetry.md) | Grafana Cloud for telemetry, one stack with an app label | 2026-06-15 | Accepted |
| [0009](0009-shared-app-template-and-ci.md) | Apps start from a shared template and use shared CI | 2026-10-08 | Accepted |
| [0010](0010-restic-backup-of-the-coolify-database.md) | Daily restic backup of the Coolify database | 2026-10-08 | Accepted |
| [0011](0011-terraform-state-in-b2-without-lock.md) | Terraform state in a versioned B2 bucket, without a lock | 2026-12-13 | Accepted |
| [0012](0012-app-database-backups-with-wal-g-on-b2.md) | App database backups: WAL-G to a per-app B2 bucket, retention by B2 lifecycle | 2026-12-13 | Accepted |
| [0013](0013-one-gpg-key-pair-private-key-offline.md) | One GPG key pair for backups, private key only offline | 2026-12-13 | Accepted |
| [0014](0014-apps-use-a-plain-database-role.md) | Apps connect as a plain database role | 2026-12-13 | Accepted |
| [0015](0015-proxy-metrics-and-access-logs.md) | Traefik metrics and access logs with client addresses | 2026-12-15 | Accepted |
| [0016](0016-traces-and-browser-telemetry.md) | Traces through Alloy on a fixed local address, Faro from the browser | 2026-12-15 | Accepted |
| [0017](0017-postgres-monitoring.md) | PostgreSQL metrics and slow queries through a read-only role | 2026-12-15 | Accepted |
| [0018](0018-app-services-in-compose.md) | App services in a compose file behind one gateway, jobs in Postgres | 2026-12-16 | Accepted |
| [0019](0019-container-log-level-from-content.md) | Container log level from the line content, not from the stream | 2026-12-16 | Accepted |
