# ADR-0013: One GPG key pair for backups, private key only offline

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

Backups in B2 must stay confidential even if the B2 account, a VPS, or the `ops-stack` machine is compromised.

## Decision

All app backups are encrypted with one GPG key pair (RSA 4096, encryption only). The public key is in the repo
(`ansible/roles/backup/files/backup-public.asc`) and on every VPS. The private key exists only in the operator's
KeePassXC. For a restore it is piped over SSH into `app-backup`, which checks its fingerprint against the public key,
keeps it in tmpfs only, and removes it afterwards, also on failure.

The key never shares a container with Postgres or `pg_restore`. Backups may have been written by an attacker who held
the VPS (its key can write), and a crafted data directory or dump can run code in the server that opens it. So a
fetch container without Postgres decrypts everything, the key is deleted, and only then does a Postgres without
network, key or backup mounts open the data.

## Consequences

- A compromised VPS cannot read its own past backups.
- Losing the KeePassXC entry means losing every backup. It is listed in `SETUP.md` among things to keep.
- During a restore the private key briefly sits in the server's RAM; a restore on a compromised server exposes it.
  `SETUP.md` therefore restores only on a rebuilt server.
- Rotating the pair requires re-encrypting or keeping the old key; not automated.

## Alternatives considered

- A key per app: more secrets to keep for no real gain with one operator.
- B2 server-side encryption only: B2 (or a stolen B2 key) could read the data.
