# ops-stack

[![Backup audit](https://github.com/rootsher/ops-stack/actions/workflows/backup-audit.yml/badge.svg)](https://github.com/rootsher/ops-stack/actions/workflows/backup-audit.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Terraform](https://img.shields.io/badge/IaC-Terraform%20%2B%20Ansible-7B42BC.svg)](terraform/)
[![Template](https://img.shields.io/badge/apps-app--template-2ea44f.svg)](https://github.com/rootsher/app-template)

A control plane for a fleet of web apps: server provisioning, deploys, telemetry and database backups.
Every app gets its own repository and its own VPS, and production
**does not depend** on `ops-stack` being switched on.

| | |
|---|---|
| Servers | Hetzner Cloud, one VPS per app (Terraform) |
| Server setup | Ansible: Docker, Grafana Alloy, database backups |
| Deploys | Coolify (self-hosted), plus a Cloudflare Tunnel that lets only GitHub webhooks in |
| CI | GitHub Actions, one shared workflow for every `app-*` repository |
| Telemetry | Grafana Cloud: metrics, logs, traces, PostgreSQL slow queries and browser errors; one dashboard with an app picker |
| Backups | Backblaze B2: 14 days of point-in-time recovery and weekly dumps kept 12 months (WAL-G), GPG-encrypted |
| Public traffic | Cloudflare (proxy, WAF, DDoS) in front of every app |

## Architecture

Three layers. Solid arrows run all the time; dashed ones only when the operator does something.

```mermaid
flowchart TB
  subgraph OPS["1 - ops-stack, the control plane"]
    direction LR
    TF[Terraform]
    AN[Ansible]
    CO[Coolify]
    CT[cloudflared]
  end

  subgraph APP["2 - app-&lt;name&gt;, one Hetzner VPS per app"]
    direction LR
    APPC[app container]
    DB[(PostgreSQL 18)]
    BK[app-backup + WAL-G]
    AL[Grafana Alloy]
    APPC --- DB --> BK
  end

  subgraph CLOUD["3 - Cloud, durable storage and the edge"]
    direction LR
    GH[GitHub]
    CF[Cloudflare]
    GC[Grafana Cloud]
    B2[(Backblaze B2)]
  end

  TF -. API .-> APP
  AN -. SSH .-> APP
  CO -. SSH, deploy .-> APP
  TF -. state .-> B2
  GH -. webhook .-> CF -. tunnel .-> CT --> CO

  User((User)) --> CF --> APPC
  AL --> GC
  BK --> B2
```

**The rule:** turning `ops-stack` off stops neither an app, nor its logs and metrics, nor its backups. The only thing
that needs `ops-stack` is shipping a new version. Verified live: Coolify stopped for over an hour while an app kept
archiving to B2 ([quickstart, step 8](specs/4-postgres-backups/quickstart.md)).

### Observability

Each VPS sends its own telemetry to Grafana Cloud, the browser sends straight there too; nothing passes through
`ops-stack`. One dashboard covers every app (picked at the top) and links to everything else: the app, its
repository and CI, Coolify, traces, the frontend view and the providers.

```mermaid
flowchart LR
  B((Browser)) -- Faro: errors, Web Vitals --> F
  B -. via Cloudflare .-> TR
  subgraph VPS["App VPS"]
    direction LR
    TR[Traefik] --> APPC[app container]
    APPC --- DB[(PostgreSQL)]
    TR -- access log --> J[journald]
    APPC -- stdout / stderr --> J
    DB -- slow query log --> J
    TR -- metrics --> AL[Grafana Alloy]
    DB -- pg_stat_statements --> AL
    APPC -- OTLP traces --> AL
    H[host] -- metrics --> AL
    J --> AL
  end
  subgraph GC["Grafana Cloud"]
    P[Prometheus]
    L[Loki]
    T[Tempo]
    F[Frontend Observability]
    D[Apps dashboard]
  end
  AL --> P & L & T
  P & L & T --> D
```

| Dashboard section | What it shows | Source |
|---|---|---|
| Host | CPU, memory, disk, load, network, disk I/O, active series | node metrics |
| HTTP traffic | requests/s, 4xx and 5xx share, p50/p95/p99 latency, top paths, slowest paths, top client IPs with country | Traefik metrics and access log |
| Access log | every request: status, method, path, duration, client IP, country, user agent | Traefik access log |
| Traces | slowest requests, each opening the full trace: Next.js render and every database query | OpenTelemetry in the app, Tempo |
| PostgreSQL | up, connections, size, cache hit ratio, deadlocks, transactions, most expensive statements, every statement over 500 ms | `pg_stat_statements`, slow query log |
| Backup | one status entry per hour | `app-backup` |
| Logs | everything else from the journal, by level, with a search box | journald (app, database, system) |
| Frontend (linked) | JavaScript errors, Web Vitals, sessions, page views | Grafana Faro in the browser |

A new app gets all of it from `baseline.yml` and `new-app.yml`; only the Faro collector is created by hand
([SETUP.md](SETUP.md), step 11).

### Deploy

```mermaid
sequenceDiagram
  participant Dev as git push (main)
  participant GH as GitHub
  participant CI as GitHub Actions
  participant CF as Cloudflare Tunnel
  participant CO as Coolify (ops-stack)
  participant VPS as App VPS
  Dev->>GH: push
  GH->>CI: shared app-ci.yml (build, tests, image)
  GH->>CF: webhook (HMAC-signed)
  CF->>CO: only the webhook path, everything else 404
  CO->>VPS: SSH: build and start the container
  VPS-->>CO: /api/health, then /api/ready
```

### Database backups

```mermaid
flowchart LR
  PG[(Postgres)] -- archive_command, at most every 60 s --> W[WAL-G]
  T[app-backup.timer, hourly] --> BASE[base backup every 24 h]
  T --> DUMP[pg_dump every 7 days]
  W --> P["B2 pitr/ (14 days)"]
  BASE --> P
  DUMP --> L["B2 ltr/ (12 months)"]
  P & L -. restore with the key from KeePassXC .-> R[app-backup restore / restore-dump]
  A[GitHub Actions, every 6 h] -. list-only key .-> P & L
```

The VPS's B2 key can read and write, never delete or change retention, so a compromised server cannot destroy
history. A restore never lets the private key meet the restored data. Every 6 hours a GitHub Actions workflow
(`backup-audit.yml`) checks every bucket from outside and fails, which e-mails the owner, when files were hidden or
overwritten or backups stopped. Details: [ADR-0012](docs/adr/0012-app-database-backups-with-wal-g-on-b2.md),
[ADR-0013](docs/adr/0013-one-gpg-key-pair-private-key-offline.md).

## Screenshots

Installation-specific names are replaced with examples. Click a picture for the full size.

### Grafana

| | |
|---|---|
| <a href="docs/images/grafana-dashboard.png"><img src="docs/images/grafana-dashboard.png" alt="Grafana: host metrics and dashboard links"></a><br>Host metrics, with links to the app, its repository, CI, Coolify, traces and the providers | <a href="docs/images/grafana-http.png"><img src="docs/images/grafana-http.png" alt="Grafana: HTTP traffic from Traefik"></a><br>HTTP traffic: requests by status, 4xx and 5xx share, latency percentiles |
| <a href="docs/images/grafana-access-log.png"><img src="docs/images/grafana-access-log.png" alt="Grafana: paths, clients and access log"></a><br>Top and slowest paths, top clients, the access log | <a href="docs/images/grafana-traces.png"><img src="docs/images/grafana-traces.png" alt="Grafana: traces table and PostgreSQL state"></a><br>Slowest requests from OpenTelemetry, and the database state |
| <a href="docs/images/grafana-trace.png"><img src="docs/images/grafana-trace.png" alt="Grafana Tempo: a trace with its spans"></a><br>One request: Next.js render and the database query inside it | <a href="docs/images/grafana-postgres.png"><img src="docs/images/grafana-postgres.png" alt="Grafana: PostgreSQL panels"></a><br>PostgreSQL: transactions, connections, most expensive statements |
| <a href="docs/images/grafana-slow-queries.png"><img src="docs/images/grafana-slow-queries.png" alt="Grafana: slow queries and backup status"></a><br>Every statement over 500 ms, and the hourly backup status | <a href="docs/images/grafana-logs.png"><img src="docs/images/grafana-logs.png" alt="Grafana: log volume and logs"></a><br>All other logs by level, with a search box |
| <a href="docs/images/grafana-frontend.png"><img src="docs/images/grafana-frontend.png" alt="Grafana Frontend Observability"></a><br>Grafana Faro: page loads, JavaScript errors and Web Vitals from the browser |  |

### Coolify

| | |
|---|---|
| <a href="docs/images/coolify-project.png"><img src="docs/images/coolify-project.png" alt="Coolify: an app project"></a><br>One project per app: the application and its database | <a href="docs/images/coolify-deployments.png"><img src="docs/images/coolify-deployments.png" alt="Coolify: deployment history"></a><br>Deployments: webhook deploys from pushes, API deploys from new-app.yml |

### Backblaze B2 and Cloudflare

| | |
|---|---|
| <a href="docs/images/backblaze-buckets.png"><img src="docs/images/backblaze-buckets.png" alt="Backblaze B2: buckets"></a><br>One private bucket per app, plus the Coolify backup and the Terraform state | <a href="docs/images/backblaze-wal.png"><img src="docs/images/backblaze-wal.png" alt="Backblaze B2: WAL segments"></a><br>Encrypted WAL segments and backup labels of one app |
| <a href="docs/images/cloudflare-dns.png"><img src="docs/images/cloudflare-dns.png" alt="Cloudflare: DNS records"></a><br>The app record is proxied; hooks is the tunnel for GitHub webhooks | <a href="docs/images/cloudflare-tunnel.png"><img src="docs/images/cloudflare-tunnel.png" alt="Cloudflare: tunnel"></a><br>The webhook tunnel |

## How far it scales

Every app is isolated on its own server, so adding apps adds capacity instead of sharing it. The limits that matter
come from the accounts behind it, not from `ops-stack`. Figures below are for the default CX23 server and the free or
entry plans; the "per app" column is measured on a running app where noted.

| Dimension | Default limit | Why | When you hit it |
|---|---|---|---|
| Apps per installation | ~95 | one B2 bucket per app, B2 allows 100 buckets per account (3 are infrastructure) | ask Backblaze for more buckets |
| Apps on the Grafana free tier | ~20 | 360-470 active series per app (measured: host, Traefik, PostgreSQL), free tier is 10,000 | paid Grafana Cloud, or drop collectors in `config.alloy.j2` |
| Apps per Cloudflare zone | ~190 | one DNS record per app, a free zone holds 200 | a second zone (domain) |
| Servers | Hetzner account limit | Hetzner sets a per-project server limit | raise it in a support request |
| CPU and memory per app | 2 vCPU, 4 GB RAM | CX23; app, database and build share it | bigger `server_type` per app in `terraform.tfvars` |
| Database size per app | ~15 GB | 40 GB disk; a restore needs twice the live data free | bigger server type or a Hetzner volume |
| Point-in-time recovery | 14 days | B2 lifecycle rules (`pitr/` hidden after 16 days) | change `days_visible` in `terraform/modules/app-backup` |
| Weekly dumps kept | 12 months | B2 lifecycle rules (`ltr/`) | same module |
| Data loss on a lost server | about 1 minute | WAL is archived at least every 60 s (measured 58-61 s) | lower `archive_timeout` |
| Public traffic | Cloudflare edge | static assets and cached pages are served by Cloudflare; only dynamic requests reach the VPS | Cloudflare cache rules, a bigger server |
| Log volume | 50 GB per month for all apps | Grafana free tier, 14-day retention; the access log adds one line per request | log less, or a paid tier |
| Traces | 50 GB per month for all apps | Grafana free tier, 14-day retention; every request is traced | sample in Alloy, or a paid tier |
| CI minutes | 2,000 per month for private app repositories | GitHub free plan; public repositories are unlimited | make app repositories public or a paid plan |

`ops-stack` itself is not in the request path: Coolify and the rest only run during provisioning and deploys, so the
machine that runs them can be small and can be switched off between deploys.

## Monthly cost

Prices without VAT, December 2026; check the providers before relying on them.

| Item | Cost | Notes |
|---|---|---|
| Hetzner Cloud CX23, per app | ~€5.99 | 2 vCPU, 4 GB RAM, IPv4 included; Hetzner changed prices twice in 2026 |
| Backblaze B2, per app | ~€0-0.10 | first 10 GB free, then $6.95/TB; restore downloads free up to 3x stored data |
| Grafana Cloud | €0 | free tier: 10k active series, 50 GB logs, 14-day retention |
| Cloudflare (DNS, proxy, WAF, Tunnel) | €0 | free plan |
| GitHub (repositories, Actions) | €0 | private repositories: 2,000 Actions minutes free; the backup audit uses ~120 |
| Coolify | €0 | self-hosted, next to ops-stack |
| **One app** | **~€6** | each further app adds the same; plus the cost of a domain |

## Getting started

Requirements: Linux, `terraform`, `uv`, `gh`, `jq`, Docker (through `sudo`), and accounts at Hetzner, Cloudflare,
Backblaze and Grafana Cloud. The full procedure from zero, including backups and token lifetimes, is in
[SETUP.md](SETUP.md).

```bash
# 0. Settings of this installation (outside Git): domain, GitHub owner, Grafana Cloud endpoints
cp ops-stack.example.yml ops-stack.yml                   # and fill it in
cp terraform/backend.hcl.example terraform/backend.hcl   # name of the Terraform state bucket

# 1. Coolify (once)
coolify/init-env.sh && (cd coolify && sudo docker compose up -d)

# 2. Server, B2 bucket and key for a new app: add it to terraform/terraform.tfvars, then
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform apply

# 3. VPS baseline: Docker, Alloy, backups, Coolify server entry
cd ansible && uv run ansible-playbook baseline.yml -l <name>

# 4. Repository from the template, DNS, database, webhook and the first deploy
uv run ansible-playbook new-app.yml -l <name>
```

The app then answers at `https://<name>-app.<domain>`. What an app must provide: [APP_CONTRACT.md](APP_CONTRACT.md).

Day to day:

| Task | How |
|---|---|
| ship a new version | `git push` to `main` in the app's repository |
| backup state | `ssh root@<ip> app-backup status`, or the "Backup" panel in Grafana |
| restore a database | [SETUP.md, "Restoring an app database"](SETUP.md#restoring-an-app-database) |
| new ops-stack machine | [SETUP.md, "New machine, with a backup"](SETUP.md#new-machine-with-a-backup) |

## Repository layout

```text
.
├── ops-stack.example.yml  settings of an installation (copy to ops-stack.yml, outside Git)
├── terraform/             servers, firewalls, B2 buckets and keys; state in B2
│   └── modules/           app-vps (server + firewall), app-backup (bucket + key)
├── ansible/
│   ├── baseline.yml       setup of every VPS
│   ├── new-app.yml        a new app, from repository to first deploy
│   ├── roles/             docker, alloy, backup, coolify_server, new_app
│   └── tests/             offline tests against fake APIs, app-backup test on a real Postgres
├── coolify/               Coolify and tunnel compose files, Docker settings, config tests
├── backup/                daily backup of the Coolify database (restic -> B2) and its restore
├── grafana/               the shared app dashboard
├── .github/workflows/     app-ci.yml (shared CI of app-*), backup-audit.yml (backup audit from outside)
├── specs/                 spec, plan, research, contracts and live test results of every change
├── docs/adr/              architecture decision records
├── SETUP.md               rebuild everything from zero
├── APP_CONTRACT.md        what an app must provide
├── CHANGELOG.md           history of changes
├── CONTRIBUTING.md        how to change this repository
└── LICENSE                MIT
```

Directories with their own rules carry a `NOTES.md` (pitfalls, conventions, how to test).

## How the project is run

Every change goes through [**ai-sdlc-plugin**](https://github.com/rootsher/ai-sdlc-plugin), a plugin
by the same author that turns a GitHub issue into a spec-driven, gated, reviewed pull request:

1. **Issue -> spec.** `/ai-sdlc:work #<n>` pulls the issue and writes `specs/<n>-<name>/spec.md` with
   [spec-kit](https://github.com/github/spec-kit); open questions are settled with the operator first.
2. **Plan -> gate.** `plan.md`, `research.md`, contracts and a `quickstart.md` of live checks. Infrastructure, security
   and data changes stop here until a human approves the plan (`status.yaml` records who and when).
3. **Tasks -> code.** `tasks.md`, one Conventional Commit per task on an `issue-<n>` branch, specialist subagents for
   Terraform, Ansible, PostgreSQL and tests.
4. **Review.** A code-reviewer and, for infrastructure or data, a security-auditor review the whole diff; their
   findings are fixed before the pull request.
5. **Pull request + handoff.** The PR closes the issue; `handoff.md` records the state for the next session.

Alongside that:

- **Decisions** live in [`docs/adr/`](docs/adr/). A replaced decision is not deleted; it is marked *Superseded*.
- **History** is in [CHANGELOG.md](CHANGELOG.md) ([Keep a Changelog](https://keepachangelog.com/en/1.1.0/)).
- **Tests** run without any real service:

  ```bash
  ansible/tests/offline.sh                        # Ansible, inventory, new-app.yml against fake APIs
  coolify/tests/config.sh                         # compose files and tunnel routes
  backup/tests/offline.sh                         # Coolify database backup
  python3 -m unittest discover -s .github/scripts # backup audit rules
  ```

- **Secrets** are never in Git in the clear: Ansible Vault, `terraform.tfvars`, `.env` and `ops-stack.yml` stay
  outside the repository, private keys only in KeePassXC.

## License

MIT, see [`LICENSE`](LICENSE).

## Decisions and reasoning

[`docs/adr/`](docs/adr/) (one record per decision), [`specs/`](specs/) (spec, plan, research and live results of every
change, in Polish).

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Author

Konrad Kowalski ([@rootsher](https://github.com/rootsher)).
