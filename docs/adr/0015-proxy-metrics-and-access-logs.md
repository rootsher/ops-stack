# ADR-0015: Traefik metrics and access logs with client addresses

- **Status:** Accepted
- **Date:** 2026-12-15

## Context

The dashboard showed host metrics and logs, but nothing about HTTP traffic: request rate, status codes, latency,
which paths are hit and by whom. Every app VPS already runs Traefik as the Coolify proxy, and every request passes
through it. Coolify keeps the proxy's compose file in its own database and rewrites it on every proxy start.

## Decision

- `baseline.yml` sets the proxy's compose file through the Coolify API (`PUT /servers/<uuid>/proxy/configuration`,
  then a proxy restart) and only when the file on the VPS differs. The file is Coolify's default plus Prometheus
  metrics on `127.0.0.1:8082` and JSON access logs on stdout.
- Alloy scrapes the metrics (`job="traefik"`), keeping only request, latency and connection series.
- Access logs reach Loki like any container log (journald). They keep the client address from Cloudflare
  (`CF-Connecting-IP`), its country, the user agent and the referer; all other headers are dropped.

## Consequences

- Client IP addresses are personal data and now sit in Grafana Cloud for its 14-day retention. Operator's decision:
  needed to see who causes traffic and errors. The request path, query string included, is logged as well: apps must
  not put secrets or tokens in URLs.
- A change of the proxy file restarts Traefik: a few seconds of failed requests on that VPS.
- After a Coolify upgrade the template must be compared with Coolify's new default, or the proxy drifts from it.

## Alternatives considered

- Editing the file on the VPS directly: Coolify would overwrite it on the next proxy start.
- Cloudflare analytics: per zone, not per app, and the free plan offers no export to Grafana.
- Dropping or hashing the IP address: rejected by the operator.
