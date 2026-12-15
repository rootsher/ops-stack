# ADR-0010: Daily restic backup of the Coolify database

- **Status:** Accepted
- **Date:** 2026-10-08

## Context

Coolify's database on the `ops-stack` machine holds the deploy configuration and SSH keys to every server. Losing that machine must not
mean rebuilding it by hand.

## Decision

`backup/ops-backup` (root, systemd timer) dumps the Coolify database daily into a restic repository in the B2 bucket
`example-ops-stack`, keeping 14 daily and 12 monthly snapshots, and proves the latest one restores (`drill`).
Secrets inside the dump are encrypted with Coolify's `APP_KEY`, which is **not** in the backup: it lives in
KeePassXC, together with the restic password.

## Consequences

- A new `ops-stack` machine is restored with one command plus two values from KeePassXC.
- The backup alone is useless to whoever steals it.
- This covers `ops-stack` only. App databases are backed up by their own VPS (ADR-0012).

## Alternatives considered

- Back up the whole Docker volume: larger, and includes data that can be regenerated.
