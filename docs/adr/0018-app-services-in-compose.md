# ADR-0018: App services in a compose file behind one gateway, background jobs in Postgres

- **Status:** Accepted
- **Date:** 2026-12-16

## Context

An app was one container built from its `Dockerfile`, deployed by Coolify with a rolling update. Apps need
background jobs, scheduled jobs and WebSockets. Running them in the web process lets a heavy job slow the site down.
Coolify's Scheduled Tasks are started by Coolify, which runs on the `ops-stack` machine, so they would put that
machine on the production path (ADR-0002). `ops-stack` should not need to know what processes an app runs.

## Decision

- The app repository describes its services in `docker-compose.yml`. Coolify runs it as a `dockercompose`
  application. `ops-stack` knows one service: `web`, on port 3000, with the fallback domain and the health checks
  of `APP_CONTRACT.md`. Everything behind `web` is the app's business.
- `app-template` puts a gateway in `web` (Caddy): `/socket.io` goes to `realtime` (socket.io), everything else to
  `next` (Next.js). Next to them runs `worker`. All of them come from the repository's one `Dockerfile`.
- Background and scheduled jobs live in the app database with pg-boss. Schedules use the policy that catches up one
  missed occurrence. No Redis, no RabbitMQ, no Coolify Scheduled Tasks.
- The worker scales inside its container: the primary process forks between `WORKER_MIN` and `WORKER_MAX`
  processes, optionally by queue length. Coolify 4.7.10 rejects `scale` and `deploy.replicas` above 1, because it
  sets a `container_name` on every service.
- Realtime has no authentication of its own. It accepts only same-origin connections, and an app adds
  authentication itself when it needs it. Events from `next` and `worker` reach it through Postgres.
- Every app VPS gets a deploy placeholder: a small Caddy container next to Traefik, behind a priority-1 catch-all
  router. While the app's containers are being replaced it answers 503 with `Retry-After` and `Cache-Control:
  no-store`.
- Queue state is read from the database by a `SECURITY DEFINER` function in the `monitoring` schema. The read-only
  monitoring role sees counts only, never job data, and the numbers are available even while the worker is down.
- An existing app is switched from `dockerfile` to `dockercompose` in place, by `new-app.yml`, so its variables and
  webhook stay.

## Consequences

- Every deploy has a short break: Coolify builds the images first, then stops the old containers and starts the
  new ones. During it the placeholder answers. Old and new versions never run side by side, so a scheduled job
  cannot run twice during a deploy.
- A failed new version is not rolled back automatically. The placeholder stays until the operator fixes it.
- Coolify gives every service every app variable, including `DATABASE_URL` for the gateway. That is accepted:
  the gateway runs no app code.
- `LISTEN` and `NOTIFY` need no privileges, so any role that can connect to the app database, the read-only
  `monitor` role included, can read and send realtime messages. Its password is readable by root and the `alloy`
  group on the VPS only. Accepted: realtime carries no secrets, and an app that adds sessions must not rely on
  realtime staying private.
- The queue statistics function is owned by `pgboss_stats`, a role without login that can read only `pgboss.job`:
  the app owns that schema, so the function must never run with more rights than the app has.
- Jobs and schedules are covered by the database backups (PITR and dumps).
- A new service or path in an app needs no change in `ops-stack` or in the Coolify panel.
- The shared CI checks the contract through `web`, so apps in other stacks still fit.

## Alternatives considered

- Keep one container and run jobs in the web process: heavy jobs slow the site.
- Separate Coolify applications per process: `ops-stack` would have to know each app's processes.
- Raw compose deployment (Coolify does not rewrite the file): replicas would work, but the domain and the
  database network would have to be written into the app repository.
- Redis or RabbitMQ for queues: another stateful service to run, back up and monitor, for loads one Postgres
  handles.
- Coolify Scheduled Tasks for cron: they depend on the `ops-stack` machine.
- A placeholder at Cloudflare: depends on the plan and per-zone configuration, while a 503 from the origin passes
  through anyway.
