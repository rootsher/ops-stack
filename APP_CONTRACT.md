# What an app must provide

An app created from `app-template` meets all of this from the start. This file is for apps that already exist and
should run within the same frame: one app, one VPS, a deploy on every push to `main`. Framework and language are up to
the app. The app describes its services in `docker-compose.yml`; the platform knows only one of them, `web`.

## Required

| Area | Requirement |
|---|---|
| Name | 1-40 characters: lowercase letters, digits, `-`; starts with a letter, ends with a letter or digit. The repository is `app-<name>` |
| Branch | `main`; every push deploys right away, without waiting for CI |
| Services | `docker-compose.yml` in the repository root, read by Coolify at every deploy (Coolify runs it as a Docker Compose application). Only `web` gets the public address and the health checks. The file must not name `ports`, domains, `env_file`, `container_name`, `network_mode: host`, or `scale` / `deploy.replicas` above 1 (Coolify rejects the deploy) |
| Service `web` | The one entry point. HTTP on `0.0.0.0:3000`; a `healthcheck` in the file; `wget` or `curl` in the image; handles `SIGTERM`. TLS ends at the proxy in front of the app. In `app-template` it is a gateway that sends `/socket.io` to `realtime` and everything else to `next` |
| `GET /api/health` | 200 while the process runs. Does not ask the database or any external service |
| `GET /api/ready` | 200 when the app can serve traffic (with a database: when the database answers), otherwise 503. No error details, `Cache-Control: no-store` |
| Other services | Anything the app needs (pages, jobs, WebSockets). Each one runs as a non-root user and publishes no ports |
| Build | Each service's image is built from the repository without secrets and without a database, within the VPS's memory (4 GB, shared with the running app) |
| Image | contains `wget` or `curl` in `web` (Coolify checks health from inside the container); no service runs as root |
| Configuration | environment variables only. Every variable reaches every service, `DATABASE_URL` included. Database: `DATABASE_URL` as `postgres://...`, PostgreSQL 18, no TLS, on the internal network |
| Database role | `app`: a plain role, not a superuser, owner of the `app` database. No `CREATE EXTENSION` of untrusted extensions, no `COPY ... PROGRAM`, no `ALTER SYSTEM`, no reading server files. Migrations work with this role |
| Start | One service runs the migrations (in `app-template`, `next`); the other services start after it is healthy. A failed migration or a missing required variable ends the service with a non-zero exit code. All of it within about 3 minutes |
| Connections | Each process keeps its database pools small: at most 5 connections by default. Processes times pool size must fit the database's connection limit |
| Stop | Every service handles `SIGTERM` and finishes its running work within its `stop_grace_period` (30 s for the worker in `app-template`) |
| Jobs | Background and scheduled jobs live in the app's database (pg-boss, schema `pgboss`), defined in one place in the code. Never Coolify Scheduled Tasks. A handler must be safe to run twice: a job is retried after a crash or a timeout |
| Sessions | cookies with the `__Host-` prefix, without `Domain`; `Origin` is checked on state changes. All apps live under one domain, so to a browser they are one site |
| WebSockets (optional) | Anonymous by default, same-origin only (`Origin` checked). An app adds authentication itself when it needs it |
| Trusting the address | neither Cloudflare IPs nor `X-Forwarded-*` headers prove who the client is |
| Logs | to stdout/stderr, one line per event in every service, without secrets or personal data: they reach Grafana unfiltered |
| Telemetry (optional) | traces: OTLP over HTTP to `OTEL_EXPORTER_OTLP_ENDPOINT` (`http://169.254.77.1:4318`, Grafana Alloy on the VPS). Browser: Grafana Faro with the URL from `FARO_URL` at run time. HTTP traffic, logs, database metrics and queue statistics need nothing from the app |
| URLs | no secrets or tokens in paths or query strings: the proxy access log keeps the full path |

An app without a database fits too: it ignores `DATABASE_URL`, and `/api/ready` returns 200. An empty database is
created anyway. An app with one process needs only `web`; `worker` and `realtime` are optional. The shared CI checks
the contract through `web`, so apps in other stacks fit as well.

## What the platform provides

- Every app variable in every service, and a network to the database for each of them. Coolify does not limit a
  variable to one service: the gateway gets `DATABASE_URL` too, which is accepted (it runs no app code).
- The domain `https://<name>-app.<domain>` for `web` on port 3000, and nothing else.
- A placeholder at the app address while no container of the app answers: 503 with `Retry-After: 15` (see
  [Deploys and the placeholder](#deploys-and-the-placeholder)).
- Logs of every service in Grafana with the app's label; traces over OTLP from every service, each tagged with its role
  (`app.role`).
- Queue statistics, if the app uses pg-boss in the schema `pgboss`: counts per queue and state, read by a monitoring
  role that never sees job data. The dashboard panels stay empty for an app without queues.

## Scaling the worker

Replicas are not allowed (Coolify rejects them), and the worker is not copied into `worker-1`, `worker-2` and so on.
The worker's main process runs the worker processes itself, inside its container:

| Variable | Default | Meaning |
|---|---|---|
| `WORKER_MIN` | 1 | Processes that always run |
| `WORKER_MAX` | `WORKER_MIN` | Upper limit. Equal to the minimum: no autoscaling |
| `WORKER_SCALE_UP_QUEUED` | 10 | Waiting jobs per process above which one more process is added |

Set them as variables of the app in the Coolify panel, then deploy: Coolify hands variables to the containers at deploy
time. No change in ops-stack is needed. Scale in small steps: processes times pool size must fit the database's
connection limit, and the VPS has 4 GB shared with the running app.

## Jobs and schedules

- Jobs are stored in the app's database, so the database backups (PITR and dumps) cover them. No Redis, no separate
  queue service.
- A cron schedule creates one job per occurrence, however many worker processes run. A tick that came due while no
  worker ran (for example during a deploy) is made up once (`missed: once`), not once per missed tick.
- Coolify Scheduled Tasks are not used for jobs or schedules: they are started by Coolify, which runs on the ops-stack
  machine, so the app would depend on it ([ADR-0018](docs/adr/0018-app-services-in-compose.md)).
- Job data never reaches logs, metrics or traces.

## Deploys and the placeholder

Every deploy has a short break. Coolify builds the new images first, while the current version keeps serving. Then it
stops the old services and starts the new ones. The break lasts from that stop until `web` is healthy.

- During the break the app address answers with the placeholder: 503, `Retry-After: 15`, `Cache-Control: no-store`,
  for every method. Cloudflare passes the 503 through, and the page is not stored by the browser or by Cloudflare.
- Measured on `demo` (2026-12-16): a push breaks the address for about 25 seconds. Single requests can time out while
  the build uses the VPS's CPU. Moving an existing app to compose once took about 3 minutes 20 seconds, and that happens
  only at the switch.
- Old and new versions never run side by side. A scheduled job therefore cannot run twice during a deploy. A tick that
  fell into the break is made up once afterwards.
- Migrations run before the new services start. A failed migration or a failed health check leaves the placeholder in
  place. The failed deploy is visible in the Coolify panel. Nothing rolls back automatically: push a fix.
- Sessions and caches kept only in memory are lost on every deploy. The container's disk is lost on deploy as well.
  Keep user files in the database, in external storage, or on a volume added by hand in Coolify.

## Shared CI

Copy `.github/workflows/ci.yml` from `app-template`. The shared CI currently expects an npm project: `.nvmrc`,
`package-lock.json` and the scripts `lint`, `typecheck` and `test`. Tests get a `DATABASE_URL` to an empty database.

For an app with `docker-compose.yml`, CI builds and starts the compose file with a test database and checks it through
`web`: both endpoints, no root in any service, a failed start with a wrong `DATABASE_URL`, and 503 from `/api/ready`
after the database stops. An app without the file is checked as a single image; that path is only for the transition
from the old layout. An app without a database or in another language needs its own CI; deploys do not depend on it.

## Moving an existing app in

`new-app.yml` accepts only a repository created from the template and never touches a foreign one. So the code moves
into a new repository:

1. Adapt the app to the table above, write its `docker-compose.yml` (service `web` on port 3000, plus the services the
   app needs) and check it locally with `docker compose up`.
2. If the name `app-<name>` is taken by the old repository, rename the old one.
3. Create the VPS and run `baseline.yml` and `new-app.yml` ([SETUP.md](SETUP.md), step 11). For now the address serves
   the plain template.
4. Add the app's other variables in Coolify. Secrets as runtime only, never build time.
5. Data: import over SSH on the VPS into the database container, before the first push of the app's code. The
   database is not public. Import as the `app` role, not `postgres`. The template created a `notes` table and a
   `drizzle` schema in it; drop them first.
6. In a clone of the new repository, replace the template's files with the app's code. Keep `.github/workflows/ci.yml`,
   and keep `docker-compose.yml` and the `Dockerfile` if they match your services. Push to `main`. The old repository
   keeps its own history.
7. Check `https://<name>-app.<domain>/api/ready`, then add the app's own domain in Coolify and Cloudflare. The record
   must go through the Cloudflare proxy, because the VPS firewall only lets Cloudflare in.

An app that was already deployed from a single `Dockerfile` is not moved this way. `new-app.yml` switches it in place
once its repository has `docker-compose.yml` on `main`; its variables, database and webhook stay. The steps are in
[SETUP.md](SETUP.md#switching-an-existing-app-to-compose). A `Dockerfile`-only app is supported only during that
transition.

The database is backed up (PITR and dumps) by the VPS, independent of `ops-stack`. Restoring:
[SETUP.md](SETUP.md#restoring-an-app-database). Files on the container's disk, including volumes added by hand in
Coolify, are not backed up.
