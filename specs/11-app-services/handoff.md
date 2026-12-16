# Handoff: 11-app-services, 2026-12-16

## What was done
- ops-stack (branch `issue-11`): placeholder container and priority-1 Traefik router (`roles/coolify_server`),
  `monitoring.pgboss_stats()` (`roles/db_monitor`, test `tests/pgboss-stats.sh` passed 38/38 on the `demo` VPS),
  Alloy custom query `pgboss_jobs`/`pgboss_oldest_seconds` (`roles/alloy`), `new-app.yml` on Docker Compose with an
  in-place switch from Dockerfile (`roles/new_app`, fakes and cases in `tests/new-app.sh`), shared CI compose path
  (`.github/workflows/app-ci.yml`), dashboard panels for jobs and realtime, HTTP latency without status 101, ADR-0018.
  `ansible/tests/offline.sh`: all checks pass.
- app-template (branch `issue-11`, draft PR rootsher/app-template#4): Caddy gateway `web`, `next`, `worker` (pg-boss
  12.42.1, `node:cluster`, autoscaler), `realtime` (socket.io, Postgres adapter, websocket only), example job, cron,
  notification. CI green (lint, typecheck, DB tests, image through `web`). Its `ci.yml` points at `@issue-11`.

## Decisions made this session
- Realtime has no authentication (clarification); Origin check only.
- Switching an app to compose takes PATCH build pack, deploy, PATCH address, deploy: Coolify 4.7.10 accepts
  `docker_compose_domains` only after it has read the compose file (two short breaks on the switch).
- Domain sent with `:3000` so Traefik knows the port; preflight compares the address without it.
- Service dependencies installed from the lockfile in their own folder (`NODE_PATH`), so OTel can instrument `pg` and
  `socket.io`.
- pg-boss stats computed live from `pgboss.job` (its own counters stop when the worker is down).

## Gate state
Plan approved (status.yaml, 2026-12-16); stage `implementing`.

## What did not work or is blocked
Nothing blocked. Not yet verified live: placeholder certificate behind Cloudflare (research R4), WebSocket timeouts,
the compose switch against real Coolify.

## Next step
T019: `uv run ansible-playbook baseline.yml -l demo`, then quickstart step 1 (placeholder 503 and certificate).
