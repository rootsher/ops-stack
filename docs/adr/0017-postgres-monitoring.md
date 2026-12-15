# ADR-0017: PostgreSQL metrics and slow queries through a read-only role

- **Status:** Accepted
- **Date:** 2026-12-15

## Context

The operator wants to catch slow queries and see the database's state next to the app's. The database runs in a
Coolify-managed container on the `coolify` network; its superuser password is unknown to ops-stack (ADR-0014).

## Decision

- `app-db-monitor` (role `db_monitor`, a systemd timer on the VPS) sets, through `docker exec` as the local superuser:
  `log_min_duration_statement = 500ms` without parameter values, `log_lock_waits`, `track_io_timing`, and
  `pg_stat_statements` (loaded at start, extension in a `monitoring` schema owned by `postgres`).
- A role `monitor` with `pg_monitor`, a random password kept on the VPS, connects from Alloy's built-in PostgreSQL
  exporter to the container's address, which the timer keeps current.
- Only a few collectors and the top 20 statements by time are sent, to stay within the series budget.
- New databases load `pg_stat_statements` from their first start; older ones are restarted once by `baseline.yml`.

## Consequences

- Slow statements appear in Loki with their text, and the most expensive ones by total and mean time on the dashboard.
- `pg_monitor` can read query texts and settings of all roles, never table data.
- Statements sent with literal values (not parameters) show those values in the slow query log.
- One restart of an existing database when this is first applied.

## Alternatives considered

- Grafana Database Observability: needs more privileges and is newer than the exporter.
- Publishing the database port on the host: a port where none is needed; the container address is enough.
- A unix socket shared with the host: the image trusts local connections, which would give the host superuser access.
