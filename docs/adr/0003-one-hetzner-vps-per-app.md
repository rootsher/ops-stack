# ADR-0003: One Hetzner Cloud VPS per app, provisioned by Terraform

- **Status:** Accepted
- **Date:** 2026-08-03

## Context

Apps are small and independent. Shared hosting would let one app's load, upgrade or compromise affect the others.

## Decision

Each app gets its own Hetzner Cloud VPS (`cx23`, `fsn1` by default) created by the reusable Terraform module
`app-vps`; adding an app is one entry in a map. Provider: the official `hetznercloud/hcloud`. Details:
`specs/1-hetzner-vps-provisioning/research.md`.

## Consequences

- Strong isolation and a simple mental model: one app, one server, one bucket, one key.
- About €4.35 per app per month, even for idle apps.
- The server type in Hetzner's API is `cx23`, not `cx22`; verified against the live API.

## Alternatives considered

- Several apps per VPS: cheaper, but couples failures and upgrades.
- Kubernetes or a managed PaaS: far more than one person needs to run.
