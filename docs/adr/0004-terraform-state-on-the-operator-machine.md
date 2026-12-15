# ADR-0004: Terraform state on the operator's machine

- **Status:** Superseded by [ADR-0011](0011-terraform-state-in-b2-without-lock.md)
- **Date:** 2026-08-03

## Context

Issue #1 needed somewhere to keep Terraform state. Only one operator runs Terraform.

## Decision

Use the default `local` backend: the state file lives on the operator's machine, outside Git.

## Consequences

- Zero setup.
- The state (which later held B2 keys) existed only on one disk, with no history. This is why it was replaced.

## Alternatives considered

- A remote backend from the start: postponed until there was a bucket to put it in.
