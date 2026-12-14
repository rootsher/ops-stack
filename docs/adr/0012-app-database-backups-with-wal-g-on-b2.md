# ADR-0012: App database backups: WAL-G to a per-app B2 bucket, retention by B2 lifecycle

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

Each app's PostgreSQL needs point-in-time recovery for recent mistakes and long-term copies for older ones. The
backups must survive a Hetzner incident and a fully compromised VPS, and must not depend on `ops-stack` (ADR-0002).

## Decision

- Backblaze B2, off-Hetzner, one private bucket `example-app-<name>` per app, created by Terraform.
- WAL-G **3.0.9**, pinned by SHA-256: continuous WAL archiving (`archive_timeout` 60 s) and a base backup every 24 h,
  under `pitr/`; a weekly `pg_dump -Fc` under `ltr/`. One hourly systemd timer on the VPS drives both.
- Retention by B2 lifecycle rules: `pitr/` hidden after 16 days, `ltr/` after 365, hidden files deleted 14 days later.
- The VPS key can list, read and write in its own bucket only. It cannot delete versions or change rules (tested), so
  an attacker can at most hide or overwrite files, which the operator recovers within 14 days.
- Restores (`app-backup restore`, `restore-dump`) build a database next to the live one; `promote` swaps it in.
- A scheduled GitHub Actions workflow (`backup-audit.yml`) with a list-only key checks every bucket from outside:
  files hidden earlier than the rules would, overwrites with other content, changed rules, stale backups. A failed
  run e-mails the owner, so the 14 days to recover hidden files start when it happens, not when someone notices.
Details: `specs/4-postgres-backups/research.md`.

## Consequences

- 14 days of point-in-time recovery and 12 months of weekly dumps; verified on `demo`.
- WAL-G 3.0.10 and later use conditional PUTs that B2 rejects (wal-g#2874). Do not upgrade without testing.
- Files inside app containers are not backed up, only the database.
- Postgres archives the first WAL segment only after its first checkpoint, about 5 minutes after start.

## Alternatives considered

- pgBackRest: enforces retention itself, so the VPS key would need delete rights.
- Coolify's scheduled backups: run from `ops-stack` and are dumps only.
- Cloudflare R2: free egress, but B2's restore egress stays within its free allowance and storage is cheaper.
