# terraform/

Provisions one Hetzner Cloud VPS and firewall per app. Module: `modules/app-vps/`; the root configuration here in
`terraform/` instantiates it with `for_each = var.apps` (one map entry = one app). Full context:
`specs/1-hetzner-vps-provisioning/` (spec, plan, research, data model, module contract).

## Pitfall: order of firewall and server creation

The firewall MUST be attached to the VPS through `firewall_ids` on the `hcloud_server` resource, never through an
`apply_to` block on the `hcloud_firewall` resource. An `apply_to` that refers to the server id reverses the
dependency, so Terraform creates the server (a real public IP, no firewall) *before* the firewall, even within one
`apply`. That is a real window without protection, not a theoretical detail (found in code review, confirmed with
`terraform graph`). After every change to `modules/app-vps/main.tf`, check with `terraform graph` that
`hcloud_server.this` depends on `hcloud_firewall.this`, not the other way round.

## What is here and what is not

- The state lives in B2 (`backend.tf`; the bucket name is in `backend.hcl`, outside Git:
  `terraform init -backend-config=backend.hcl`). Key: `~/.config/ops-stack/b2-credentials`.
  The state holds the apps' B2 keys in clear text, so never copy it anywhere else.
- **No state lock.** `use_lockfile` does not work: B2 answers 501 to a conditional write (verified 2026-10-08).
  Never run two `apply` at once.
- Every state write is a new version of the file, and the key cannot delete it. Rolling back: download an older
  version from B2, raise its `serial` above the current one and use `terraform state push`.
- No CI for this directory: checks are a manual `terraform fmt`/`validate`/`plan`
  (see `specs/1-hetzner-vps-provisioning/quickstart.md`).
- Software inside the VPS (Docker, Coolify server entry, Alloy, backups) is a separate stage (Ansible), not here.
- `terraform.tfvars` (the real one, with tokens) is ignored by Git; only `terraform.tfvars.example` with fake
  documentation IPs (RFC 5737) is committed.

## Firewall and keys

- Ports 80/443 are open only to Cloudflare's ranges (list in `modules/app-vps/main.tf`, source: cloudflare.com/ips).
  So every app domain must go through the Cloudflare proxy.
- `ssh_allowed_ips` is the public address of the machine that runs `ops-stack`. If it changes, new deploys stop until
  `terraform.tfvars` is fixed and applied; running apps are not affected.
- Coolify's public key reaches a server only when it is created. `ignore_changes` on `ssh_keys` keeps an existing
  server from being rebuilt when the key changes.
- New servers get two keys: Coolify's (`coolify_ssh_public_key`) and the operator's (`operator_ssh_public_key`, for
  Ansible, `ansible/`). The operator's key also reaches a server only at creation; existing servers do not get it
  through `apply` (`ssh_keys` is in `ignore_changes`). Rebuilding an existing server with the operator's key:
  `terraform apply -replace` (steps in `specs/3-ansible-agent-baseline/quickstart.md`). It deletes the data on the
  server.

## Backup buckets

- `modules/app-backup/`: the bucket `<b2_bucket_prefix>-app-<name>`, its retention and the VPS key. Retention is
  enforced by B2, not by the VPS.
- The VPS key never gets `deleteFiles`. Without `listBuckets`, the B2 S3 API answers 403.
- `backup_audit_key` (root `main.tf`): a list-only key for the backup audit on GitHub Actions.
- The bucket has `prevent_destroy`: removing an app from `terraform.tfvars` stops at `plan`. The backups stay if the
  bucket leaves the state first: `terraform state rm 'module.backup["<name>"].b2_bucket.this'`, then `apply`.
