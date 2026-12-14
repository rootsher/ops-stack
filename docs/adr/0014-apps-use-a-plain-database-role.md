# ADR-0014: Apps connect as a plain database role

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

Until issue #4 apps connected as the PostgreSQL superuser. A superuser can run shell commands
(`COPY ... TO PROGRAM`), read server files and change `archive_command`, so an SQL injection in an app would become
code execution on the database container and could switch backups off.

## Decision

`new-app.yml` creates the database with superuser `postgres` (password drawn by Coolify, never read by anyone) and a
plain role `app` that owns database `app`, created by `init-app-role.sh` on the first start. `DATABASE_URL` uses `app`.

## Consequences

- `app` is denied `COPY ... PROGRAM`, `pg_read_file` and `ALTER SYSTEM`; migrations still work (verified on `demo`).
- The role is created only on the first start, so an existing database cannot be converted: it must be recreated
  (`new-app.yml` refuses and explains).
- Apps that need untrusted extensions must get them installed by the operator.

## Alternatives considered

- Keep the superuser and rely on app code: one bug away from losing backups.
- A separate migration role with DDL rights and a runtime role with DML only: stronger, but more for every app to
  manage; can be added later.
