# ops-stack

Central toolkit for managing and overseeing the full SDLC of a personal app ecosystem:
infrastructure provisioning, deployment, and monitoring. It runs on one machine of the operator's
choice, which may be switched off at any time.

## Three-layer architecture

1. **`ops-stack`** (this repo) - the control plane. Provisioning tooling, the deploy
   orchestrator (Coolify), and read-only observability access.
2. **`app-*`** - one GitHub repo + one dedicated Hetzner VPS per application (one app per
   VPS). Each app is fully autonomous: independent of the other apps and of `ops-stack`'s
   availability. Each app ships its own logs/metrics to the cloud and performs its own
   database backups (PITR and LTR).
3. **Cloud** - external, durable storage for telemetry and backups. `ops-stack` only *reads*
   from this layer; apps write to it directly, never through `ops-stack`.

## Core constraint - read this before proposing anything

**`ops-stack` must never be on the critical path for production.** Turning off the machine
`ops-stack` runs on must not affect: a running app, an app's ability to ship logs/metrics, or
an app's ability to take backups. When scoping or reviewing work, flag anything that would
make an app's uptime, telemetry, or backups depend on `ops-stack` being online.

Deployment is the one exception worth naming explicitly: triggering a *new* deploy does
require `ops-stack` (and the machine it runs on) to be up, since Coolify lives there. An
already-deployed app keeps running and keeps collecting telemetry/backups with `ops-stack`
fully offline - you just can't ship a new version until it's back.

## Where things are

- `SETUP.md`: rebuild everything from zero, manual steps, what to back up, token expiry dates.
- `APP_CONTRACT.md`: what an app must provide, and how to bring in an existing one.
- `backup/ops-backup`: daily encrypted restic backup of the Coolify database to B2 (no keys: `APP_KEY` is in KeePassXC), plus restore.
  Runs as root from `/usr/local/sbin`; after changing it run `setup` again. Tests: `backup/tests/offline.sh`.
- `.github/workflows/app-ci.yml`: CI shared by every `app-*` repo through `@main`. A merge here changes CI in
  all apps at once. It never blocks deploys. Checks the compose layout through `web`; a repo without
  `docker-compose.yml` gets the transitional single-image check.
- `ansible/new-app.yml`: adds an app as a Docker Compose application (repo from `rootsher/app-template`, DNS, Coolify,
  webhook, first deploy), or switches an existing `Dockerfile` app to compose in place. `APP_CONTRACT.md` and
  `SETUP.md` ("Switching an existing app to compose").
- `ansible/roles/coolify_server/files/placeholder/`: the deploy placeholder (503 page and its Caddy config) that answers
  at an app's address while its services are replaced.
- `ansible/roles/db_monitor/files/app-db-monitor` (`monitoring.pgboss_stats()`) and
  `ansible/roles/alloy/files/pgboss-queries.yaml`: queue statistics for the dashboard, numbers only.
- `ansible/roles/backup/`: per-app database backups, run on each VPS. See `ansible/NOTES.md`; design in `specs/4-postgres-backups/`.
- `terraform/`: state lives in B2, not on disk. See `terraform/NOTES.md`.
- `ops-stack.yml` (outside Git; template `ops-stack.example.yml`), `terraform/terraform.tfvars` and
  `terraform/backend.hcl` hold everything specific to this installation: domain, GitHub owner, Grafana Cloud
  endpoints, bucket names. Never write those values into tracked files: the repository is meant to be publishable.

## Technology choices

Decided in chat (2026-06-15); implementation progress is tracked in the issues below.

- **Compute**: Hetzner Cloud VPS, one per app (CX23-class, ~€4.35/mo each as of 2026-12;
  Hetzner's API lists this tier as `cx23`, not `cx22` - confirmed against the live API
  while implementing issue #1).
- **IaC**: Terraform provisions (VPS, Hetzner Cloud Firewall, network, per-app B2 bucket and key); Ansible
  configures what's installed on a VPS after creation (Docker, Grafana Alloy, backups; see `ansible/`).
  Terraform state is a private B2 bucket (`example-terraform-state`), every version kept. B2 has no
  conditional writes, so there is no state lock: never run two applies at once.
- **CI/CD**: CI entirely on GitHub Actions (build/test), in each `app-*` repo. CD (the actual
  release) is triggered from `ops-stack`, which runs **Coolify** (self-hosted, free) as the
  single deploy orchestrator for every app - no per-VPS deploy tooling. Coolify is exposed to
  GitHub's webhooks via a **Cloudflare Tunnel** (no open port on the home network). The tunnel
  forwards only the GitHub webhook path; the Coolify panel is reachable on `127.0.0.1` only.
  Runs on regular Docker through `sudo` (operator not in the `docker` group). See
  `coolify/NOTES.md`.
- **App VPS shape**: every `app-*` VPS runs the same baseline (Docker, Grafana Alloy, and a
  Coolify server entry reached over SSH; Coolify has no agent process on the VPS) regardless of
  the app's internal stack. A shared Ansible playbook provides this baseline, including the database
  backup. The apps themselves will usually (not necessarily) share one
  internal stack: **Next.js + React + Node + Postgres**.
- **Telemetry (logs, metrics, traces, browser)**: **Grafana Cloud** (hosted, free tier first: 10k active
  series, 50GB each logs/traces/profiles, 14-day retention). Self-hosting Grafana/Loki/Mimir
  next to `ops-stack` was deliberately rejected - the ingest path needs an always-on, publicly
  reachable service, which the `ops-stack` machine is not required to be. Per-app separation is via an `app` label set from
  the provisioning variable, not via separate Grafana Cloud stacks (that would fragment the
  free-tier quota). One Grafana stack, one dashboard templated with an `$app` picker variable:
  adding app N+1 needs zero manual Grafana work. Logs are read from journald (container logs
  included, via Docker's journald driver). Metrics: host, Traefik (HTTP traffic) and PostgreSQL; traces over OTLP
  through Alloy on the VPS; Grafana Faro in the browser. ADRs 0015 to 0017.
- **Backups (PITR + LTR)**: **Backblaze B2**, deliberately off-Hetzner for real
  disaster-recovery isolation. Each app's VPS runs **WAL-G 3.0.9** (pinned: from 3.0.10 base
  backups to B2 fail, [wal-g#2874](https://github.com/wal-g/wal-g/issues/2874)) against its own
  private bucket `example-app-<name>`. Continuous WAL archiving gives point-in-time recovery for
  14 days; a `pg_dump` runs weekly and is kept 12 months. Retention is enforced by B2 lifecycle
  rules, not by the VPS. The VPS key can write but never delete. Everything is encrypted with one
  GPG key pair; the private key lives only in KeePassXC. pgBackRest was rejected: it enforces
  retention itself, so it needs delete rights. B2 over Cloudflare R2: restore egress stays inside
  B2's free allowance and storage is cheaper.
- **Network security - layered, not either/or**: Hetzner Cloud Firewall (network perimeter:
  SSH restricted to the owner's IP, internal ports never public) + Cloudflare (L7 WAF/DDoS in
  front of each app's public domain). Ports 80/443 accept only Cloudflare's IP ranges, so the
  server cannot be reached directly. Those ranges are shared by all Cloudflare customers, so an
  app must not treat them as proof that a request passed this zone's rules.
- **App services and jobs**: each app's `docker-compose.yml` runs its services (gateway `web`, `next`, `worker`,
  `realtime`) on its own VPS; Coolify knows only `web`. Background and scheduled jobs live in the app's Postgres
  (pg-boss), not in Coolify Scheduled Tasks; WebSockets use socket.io with the Postgres adapter. A deploy has a short
  break, covered by a 503 placeholder. [ADR-0018](docs/adr/0018-app-services-in-compose.md).
- **Domains**: every app gets a fallback address `<name>-app.example.com` (proxied by
  Cloudflare) that works alongside its own domain. One level deep on purpose: the free
  Cloudflare certificate does not cover `x.y.example.com`.

## Current status

Issue #1 is done (`terraform/`). Issue #2 (`coolify/`) works end to end: a push
to `rootsher/app-demo` deploys to the `demo` VPS at `demo-app.example.com` through the
`hooks.example.com` tunnel. Five GitHub issues capture the minimal path to get one app
running end-to-end (provisioned, deployable, observed, backed up), in dependency order:

1. #1 - Terraform: VPS + firewall on Hetzner
2. #2 - Coolify + Cloudflare Tunnel for GitHub webhooks
3. #3 - Ansible: shared agent baseline on the app VPS
4. #4 - Postgres PITR + LTR backups to Backblaze B2
5. #5 - Grafana Cloud + Alloy, per-app breakdown

#3 depends on #1 and #2 (needs a VPS, and registers into Coolify). #5 is delivered in the same
PR as #3 (`ansible/` plus `grafana/app-dashboard.json`). #4 depends on #3 (it needs a real
app/database running to back up). The #3/#5 code is verified live on `demo` (2026-10-08)
and merged in PR #10.

Issue #9 (`rootsher/app-template`, shared CI, `ansible/new-app.yml`) is verified live on `demo`
(2026-10-08): `app-demo` runs on the template with a Postgres database, backed up since 2026-12-13.

Issue #4 is implemented on branch `issue-4`: Terraform state in B2, per-app buckets and keys, the
backup role, `app-backup` on the VPS, and the plain `app` database role. Live checks on `demo` are
recorded in `specs/4-postgres-backups/quickstart.md` (2026-12-13): backups to B2, point-in-time and dump restores,
the limits of the VPS key, and backups with Coolify stopped for over an hour all verified.

Issue #11 (app services) is implemented on branch `issue-11`: every app is a Docker Compose application with the
gateway `web` in front of `next`, a `worker` for pg-boss jobs and cron schedules, and `realtime` for WebSockets.
Every VPS answers a 503 placeholder while an app's services are replaced, and the dashboard shows queue and WebSocket
panels. Verified live on `demo` (2026-12-16): a push breaks the address for about 25 seconds, the switch of an existing
app about 3 minutes once; decision in [ADR-0018](docs/adr/0018-app-services-in-compose.md).

Decisions are recorded in `docs/adr/` (one file each, English); history in `CHANGELOG.md`. A new architecture,
security or operations decision gets a new ADR; a changed one marks the old ADR superseded.

Deliberately deferred, not in scope yet: Cloudflare Access on the tunnel, Authenticated Origin Pulls, WAF rules beyond Cloudflare's managed defaults,
per-app alerting, automated restore drills. (Backup buckets are audited from GitHub Actions, `backup-audit.yml`.) Revisit once the above five are
done and a real app exists to test them against.
