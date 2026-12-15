# ADR-0005: Local Coolify as the single deploy orchestrator, webhooks through a Cloudflare Tunnel

- **Status:** Accepted
- **Date:** 2026-08-03

## Context

Pushes to `main` in an `app-*` repo should deploy that app. Coolify is free and handles builds, containers and
proxies over SSH, but its panel holds SSH keys to every server and must not be exposed. The home network has no
public port.

## Decision

Run Coolify on the `ops-stack` machine with our own pinned `compose.yaml` (not the upstream installer, which needs root and rewrites
`daemon.json`), all ports bound to `127.0.0.1`, Docker only through `sudo`. GitHub webhooks reach it through a
locally managed Cloudflare Tunnel whose ingress allows **one exact webhook path**; everything else returns 404.
Coolify checks the HMAC signature of each webhook. Details: `specs/2-coolify-cloudflare-tunnel/research.md`.

## Consequences

- One deploy tool for every app; no agents on the VPSes.
- The panel is reachable only from the `ops-stack` machine.
- Deploys need the `ops-stack` machine on (see ADR-0002).
- The Coolify database holds secrets; it is backed up daily (ADR-0010).

## Alternatives considered

- Per-VPS deploy tooling (GitHub Actions over SSH, Kamal): one pipeline per app to maintain, deploy keys in CI.
- Exposing Coolify through the tunnel with Cloudflare Access: deferred; not needed while only the webhook is public.
