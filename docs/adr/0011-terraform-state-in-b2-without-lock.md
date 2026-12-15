# ADR-0011: Terraform state in a versioned B2 bucket, without a lock

- **Status:** Accepted
- **Date:** 2026-12-13
- **Note:** Supersedes [ADR-0004](0004-terraform-state-on-the-operator-machine.md).

## Context

From issue #4 the Terraform state holds a B2 application key per app. A state file only on one machine's disk could be
lost, and had no history.

## Decision

Use the `s3` backend against B2's S3 API in the private bucket `example-terraform-state`, which keeps every version.
Access with a dedicated key `terraform-state` limited to that bucket and without `deleteFiles`, stored in
`~/.config/ops-stack/b2-credentials` (0600). `use_lockfile = false`: B2 does not support conditional writes and
answers 501 (tested).

## Consequences

- Every state version is kept and an older one can be read back; the state key cannot delete versions (tested).
- **No state lock: never run two `terraform apply` at once.** Acceptable with one operator.
- The key needs `listBuckets`, otherwise reads return 403.

## Alternatives considered

- Terraform Cloud / HCP: another account and a third party holding the secrets.
- Keep the state local and back it up with restic: works, but adds a second copy to manage.
- Cloudflare R2 (supports conditional writes): would split storage across two vendors for one feature.
