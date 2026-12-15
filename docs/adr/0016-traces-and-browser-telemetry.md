# ADR-0016: Traces through Alloy on a fixed local address, Faro straight from the browser

- **Status:** Accepted
- **Date:** 2026-12-15

## Context

Logs and metrics showed that a request was slow or failed, not where the time went. Errors in the browser were not
seen at all. Sentry was considered for errors; Grafana Cloud already includes Tempo (traces) and Frontend
Observability (Faro), within the free tier.

## Decision

- Apps from `app-template` export traces with OpenTelemetry (Next.js spans and one span per database query) over
  OTLP/HTTP to Grafana Alloy on their VPS. Alloy listens on `169.254.77.1:4318`, an address on a dummy interface that
  exists on every VPS from boot on, and forwards to the Grafana Cloud OTLP gateway with the VPS token
  (`traces:write` added to its policy). Alloy sets `service.name` to the app name.
- The address is a default in the template's `Dockerfile`: no variable in Coolify, no token in the app.
- Faro runs in the browser and sends to its Grafana Cloud collector directly; its URL is public by design and comes
  from `FARO_URL` at run time through `/api/client-config`, so one image serves any configuration.
- No Sentry for now.

## Consequences

- A new app traces from its first deploy without any step; Faro needs one manual step per app (SETUP.md).
- The app never holds a Grafana credential. Traces depend on Alloy on the VPS, like logs and metrics, never on
  `ops-stack`.
- Query text in spans keeps placeholders; parameter values are not recorded.
- Faro sees page URLs, user agents and client addresses (the collector), like the proxy log (ADR-0015). Session
  replay stays off.
- If error grouping in Grafana proves too weak, Sentry can be added next to it.

## Alternatives considered

- Apps sending OTLP to Grafana Cloud directly: a write token in every app's environment.
- Alloy on the Docker network gateway: its address differs per VPS and exists only after Coolify creates the network.
- `@vercel/otel`: its peer dependency ranges conflict with current OpenTelemetry packages.
- Sentry: a second tool and account for what Grafana Cloud covers.
