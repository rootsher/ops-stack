# ADR-0007: Ansible baseline on every app VPS

- **Status:** Accepted
- **Date:** 2026-08-03

## Context

Every app VPS needs the same software regardless of the app's own stack: a container runtime, telemetry, backups and
a registration in Coolify.

## Decision

One playbook, `ansible/baseline.yml`, with roles `docker`, `alloy`, `backup` and `coolify_server`. `ansible-core` is
pinned in `uv.lock` and run through `uv run` (no `sudo`, reproducible). The inventory comes from `terraform output`
(`inventory.sh`), so Terraform stays the single list of servers. Secrets are in Ansible Vault outside Git. Details:
`specs/3-ansible-agent-baseline/research.md`.

## Consequences

- Rerunning the playbook is safe and reports `changed=0` when nothing drifted.
- New baseline software is a new role in the same playbook.
- Coolify registration happens from the `ops-stack` machine through its API; nothing on the VPS talks to Coolify.

## Alternatives considered

- cloud-init only: runs once, cannot converge later changes.
- Coolify-managed services for telemetry and backups: would tie them to `ops-stack` (ADR-0002).
