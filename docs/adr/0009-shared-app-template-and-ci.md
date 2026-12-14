# ADR-0009: Apps start from a shared template and use shared CI

- **Status:** Accepted
- **Date:** 2026-10-08

## Context

Every app needs the same plumbing: health and readiness endpoints, migrations at start, a Dockerfile that Coolify can
check, CI, and the resources around it (repo, DNS, Coolify project, database, webhook).

## Decision

A template repo `rootsher/app-template` (Next.js, Drizzle, PostgreSQL 18) and one reusable workflow
`.github/workflows/app-ci.yml` that every `app-*` calls with `@main`. `ansible/new-app.yml` creates everything for a new
app and checks everything before its first write; it never deletes. What an app must provide is written down in
`APP_CONTRACT.md`. Details: `specs/9-app-template/research.md`.

## Consequences

- A new app goes from nothing to deployed with one command.
- A change to `app-ci.yml` on `main` changes CI for all apps at once. CI never blocks a deploy.
- Apps on another stack are possible as long as they meet `APP_CONTRACT.md`.

## Alternatives considered

- Copy-paste CI per repo: drifts.
- A GitHub template without a setup playbook: leaves DNS, Coolify and secrets as manual steps.
