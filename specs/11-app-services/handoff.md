# Handoff: 11-app-services, 2026-12-16

## What was done
- PR rootsher/ops-stack#12 (branch `issue-11`): deploy placeholder, `new-app.yml` on Docker Compose with in-place
  switch, `monitoring.pgboss_stats()` owned by `pgboss_stats`, Alloy queue metrics, shared CI compose path with a ban
  list, dashboard panels, ADR-0018, docs and README diagrams.
- PR rootsher/app-template#4 (draft): gateway, next, worker (pg-boss, cluster, autoscaler), realtime (socket.io,
  own pg_notify emitter), limits on the example route. CI green.
- `app-demo` runs the new layout on `demo` (pushed to its `main`); results in `quickstart.md`.

## Decisions made this session
- Realtime without authentication; Origin check, https only in production.
- `@socket.io/postgres-emitter` 0.1.1 dropped: incompatible with adapter 0.5.0 (no `nsp`).
- Stats function never owned by a superuser (security audit): app code inside it runs as `pgboss_stats`.
- LISTEN/NOTIFY reachable by any role with access to the app database: accepted, documented in ADR-0018.

## Gate state
Plan approved 2026-12-16; stage `handed-off`.

## What did not work or is blocked
Nothing blocked. Not verified live: SC-001, SC-002, 30-minute SC-003. Screenshots of the new panels not taken.

## Next step
Merge ops-stack#12, then switch `ci.yml` in app-template and app-demo back to `@main`, then merge app-template#4.
