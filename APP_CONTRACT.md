# What an app must provide

An app created from `app-template` meets all of this from the start. This file is for apps that already exist and
should run within the same frame: one app, one VPS, a deploy on every push to `main`. Framework and language are up to
the app.

## Required

| Area | Requirement |
|---|---|
| Name | 1-40 characters: lowercase letters, digits, `-`; starts with a letter, ends with a letter or digit. The repository is `app-<name>` |
| Branch | `main`; every push deploys right away, without waiting for CI |
| Build | `Dockerfile` in the repository root. Builds without secrets, without a database, and within the VPS's memory (4 GB, shared with the running app) |
| Port | HTTP on `0.0.0.0:3000`. TLS ends at the proxy in front of the app |
| `GET /api/health` | 200 while the process runs. Does not ask the database or any external service |
| `GET /api/ready` | 200 when the app can serve traffic (with a database: when the database answers), otherwise 503. No error details, `Cache-Control: no-store` |
| Image | contains `wget` or `curl` (Coolify checks health from inside the container); the process does not run as root |
| Configuration | environment variables only. Database: `DATABASE_URL` as `postgres://...`, PostgreSQL 18, no TLS, on the internal network |
| Database role | `app`: a plain role, not a superuser, owner of the `app` database. No `CREATE EXTENSION` of untrusted extensions, no `COPY ... PROGRAM`, no `ALTER SYSTEM`, no reading server files. Migrations work with this role |
| Start | migrations first, then the server. A failed migration or a missing required variable ends the process with a non-zero exit code. All of it within about 3 minutes |
| Stop | handles `SIGTERM` (the server is started with `exec`) |
| Sessions | cookies with the `__Host-` prefix, without `Domain`; `Origin` is checked on state changes. All apps live under one domain, so to a browser they are one site |
| Trusting the address | neither Cloudflare IPs nor `X-Forwarded-*` headers prove who the client is |
| Logs | to stdout/stderr, without secrets or personal data: they reach Grafana unfiltered |
| Telemetry (optional) | traces: OTLP over HTTP to `OTEL_EXPORTER_OTLP_ENDPOINT` (`http://169.254.77.1:4318`, Grafana Alloy on the VPS). Browser: Grafana Faro with the URL from `FARO_URL` at run time. HTTP traffic, logs and database metrics need nothing from the app |
| URLs | no secrets or tokens in paths or query strings: the proxy access log keeps the full path |

An app without a database fits too: it ignores `DATABASE_URL`, and `/api/ready` returns 200. An empty database is
created anyway.

## Consequences of zero-downtime deploys

For a moment the old and the new version run side by side, so:

- migrations must be backward compatible; dropping or renaming a column goes into a separate, later deploy,
- scheduled jobs inside the app process may run twice during that moment,
- sessions and caches kept only in memory are lost on every deploy.

The container's disk is lost on deploy as well. Keep user files in the database, in external storage, or on a volume
added by hand in Coolify.

## Shared CI

Copy `.github/workflows/ci.yml` from `app-template`. The shared CI currently expects an npm project: `.nvmrc`,
`package-lock.json` and the scripts `lint`, `typecheck` and `test`. Tests get a `DATABASE_URL` to an empty database.
CI also checks the image: both endpoints, no root, a failed start with a wrong `DATABASE_URL`, and 503 from
`/api/ready` after the database stops. An app without a database or in another language needs its own CI; deploys do
not depend on it.

## Moving an existing app in

`new-app.yml` accepts only a repository created from the template and never touches a foreign one. So the code moves
into a new repository:

1. Adapt the app to the table above and check the image locally.
2. If the name `app-<name>` is taken by the old repository, rename the old one.
3. Create the VPS and run `baseline.yml` and `new-app.yml` ([SETUP.md](SETUP.md), step 11). For now the address serves
   the plain template.
4. Add the app's other variables in Coolify. Secrets as runtime only, never build time.
5. Data: import over SSH on the VPS into the database container, before the first push of the app's code. The
   database is not public. Import as the `app` role, not `postgres`. The template created a `notes` table and a
   `drizzle` schema in it; drop them first.
6. In a clone of the new repository, replace the template's files with the app's code, keep
   `.github/workflows/ci.yml`, and push to `main`. The old repository keeps its own history.
7. Check `https://<name>-app.<domain>/api/ready`, then add the app's own domain in Coolify and Cloudflare. The record
   must go through the Cloudflare proxy, because the VPS firewall only lets Cloudflare in.

The database is backed up (PITR and dumps) by the VPS, independent of `ops-stack`. Restoring:
[SETUP.md](SETUP.md#restoring-an-app-database). Files on the container's disk, including volumes added by hand in
Coolify, are not backed up.
