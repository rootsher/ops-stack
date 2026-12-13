# ADR-0006: Layered network security: Hetzner Cloud Firewall plus Cloudflare-only HTTP

- **Status:** Accepted
- **Date:** 2026-08-03

## Context

An app VPS has a public IP. It should be reachable only the ways we intend.

## Decision

Two layers, not either/or. Hetzner Cloud Firewall, attached at creation (`firewall_ids`, so there is no window
without it), default deny: SSH only from the operator's IPs (a required variable without a default), ports 80/443
only from Cloudflare's published ranges, nothing else. In front of every public name: Cloudflare proxy with its
managed WAF and DDoS protection.

## Consequences

- The origin cannot be reached directly over HTTP.
- Cloudflare ranges are shared by all Cloudflare customers, so an app must not treat them as proof that a request
  passed our zone's rules. Authenticated Origin Pulls are deferred.
- Changing the operator's IP requires a `terraform apply`.

## Alternatives considered

- Firewall only: no WAF, origin IP exposed through DNS.
- Cloudflare only: any scanner could reach the origin directly.
