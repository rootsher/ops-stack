# ADR-0002: ops-stack stays off the production critical path

- **Status:** Accepted
- **Date:** 2026-06-15

## Context

`ops-stack` runs on one machine of the operator's choice, which may be turned off, rebooted or reinstalled. The apps it manages are
used by other people and must not go down with it.

## Decision

Three layers: `ops-stack` (control plane, local), `app-*` (one repo and one VPS per app, autonomous), and cloud
services for durable data (Grafana Cloud, Backblaze B2). Apps write telemetry and backups to the cloud **directly**;
`ops-stack` only reads. Turning the `ops-stack` machine off must not affect a running app, its logs and metrics, or its backups.
The one accepted exception: a *new* deploy needs Coolify, which runs next to `ops-stack`.

## Consequences

- Every proposal is checked against this rule; anything scheduled for an app runs on its VPS (systemd timers), never
  in Coolify or on the `ops-stack` machine.
- No new release while the `ops-stack` machine is off. Acceptable for a personal ecosystem.
- Verified live for backups: Coolify stopped for over an hour while `demo` kept archiving WAL to B2
  (`specs/4-postgres-backups/quickstart.md`, step 8).

## Alternatives considered

- A hosted control plane (Coolify Cloud, a small always-on server): costs money and adds another thing to secure,
  for no gain at this scale.
- Pull telemetry and backups through `ops-stack`: simpler credentials, but couples production to the `ops-stack` machine.
