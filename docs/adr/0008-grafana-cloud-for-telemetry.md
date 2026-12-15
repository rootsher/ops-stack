# ADR-0008: Grafana Cloud for telemetry, one stack with an app label

- **Status:** Accepted
- **Date:** 2026-06-15

## Context

Apps must ship logs and metrics somewhere that is always on and publicly reachable. The `ops-stack` machine need not be either.

## Decision

Grafana Cloud free tier. Grafana Alloy on each VPS reads journald (container logs included through Docker's
journald driver) and host metrics, and labels everything with `app`. One stack and one dashboard with an `$app`
variable: adding an app needs no Grafana work. The VPS token can only write.

## Consequences

- No telemetry infrastructure to run; 14-day retention and free-tier quotas are the limits.
- Only host metrics, since each VPS runs one app.

## Alternatives considered

- Self-hosted Grafana, Loki and Mimir next to `ops-stack`: the ingest path would depend on that machine (ADR-0002).
- One Grafana stack per app: fragments the free quota.
