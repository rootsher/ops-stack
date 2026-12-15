# Contributing

Changes to this repository go through [ai-sdlc-plugin](https://github.com/rootsher/ai-sdlc-plugin): a GitHub issue
becomes a spec, a plan, tasks and a reviewed pull request. [`NOTES.md`](NOTES.md) and the `NOTES.md` file of each
directory are the canonical rules for any work here; this file is the short entry point.

## Before you open a PR

Check [`docs/adr/`](docs/adr/) and [`specs/`](specs/) first. If your change touches something already decided (an
ADR) or already specified (a spec folder), start from that instead of re-arguing or re-discovering it.

For anything beyond a small fix, open an issue first so the approach can be agreed before you invest in the diff,
especially if it touches backups, restores, the firewall, secrets or the shared CI.

## What belongs here

- **The control plane only.** Provisioning, deploys and read-only telemetry access. Nothing may put `ops-stack` on the
  production critical path: a running app, its logs and metrics, and its backups must keep working with `ops-stack`
  switched off ([ADR-0002](docs/adr/0002-ops-stack-off-the-production-critical-path.md)).
- **No installation-specific values.** Domain, GitHub owner, Grafana endpoints and bucket names live in
  `ops-stack.yml`, `terraform/terraform.tfvars` and `terraform/backend.hcl`, all outside Git. Committed files use
  example values (`example.com`, `example-app-<name>`).
- **No secrets, ever,** not even encrypted ones other than the Ansible Vault. Private keys stay in a password manager.

## Local setup

```bash
$ terraform version
$ uv --version      # runs Ansible from ansible/uv.lock
$ gh --version      # used by new-app.yml
$ cp ops-stack.example.yml ops-stack.yml
$ cp terraform/backend.hcl.example terraform/backend.hcl
```

Full setup, accounts and tokens: [`SETUP.md`](SETUP.md). Before pushing, run what applies to your change:

```bash
$ ansible/tests/offline.sh                        # Ansible, inventory, new-app.yml against fake APIs
$ coolify/tests/config.sh                         # compose files and tunnel routes
$ backup/tests/offline.sh                         # Coolify database backup
$ python3 -m unittest discover -s .github/scripts # backup audit rules
$ terraform -chdir=terraform fmt -check -recursive
```

`ansible/tests/app-backup.sh` needs root and Docker and runs on a VPS (see its header); run it after any change to
`ansible/roles/backup/`.

## Making a change

- **Branching**: a small, low-risk change (docs, wording) can go straight to `main`. Anything that changes behaviour
  (a role, a module, a workflow, `app-backup`) goes through a branch and PR, `issue-<n>` when it comes from an issue.
- **Commits**: [Conventional Commits](https://www.conventionalcommits.org) (`feat:`, `fix:`, `docs:`, `chore:`,
  `refactor:`, `test:`), English, one commit per task, no AI-tool trailers or mentions.
- **Language**: code, commits, docs and ADRs in English; specs (`specs/`) and GitHub issues in Polish.
- **ADRs**: add one under [`docs/adr/`](docs/adr/) when the PR makes an architectural, security or operations
  decision, not for routine fixes. English, numbered sequentially; a replaced decision is marked *Superseded*, never
  deleted. Index: [`docs/adr/README.md`](docs/adr/README.md).
- **Changelog**: add a line under `[Unreleased]` in [`CHANGELOG.md`](CHANGELOG.md) for anything an operator would
  notice.
- **Shared CI**: `.github/workflows/app-ci.yml` is used by every `app-*` repository through `@main`. A change there
  changes CI in all apps at once; test it on one app first.
- **Backups and restores**: the restore path treats data in B2 as untrusted and never brings the private key together
  with Postgres. A change there needs a security review and a passing `app-backup.sh`.

## Opening the PR

Describe *why*, not just *what*; link the issue (`Closes #<n>`) or ADR it resolves. List what you ran and, for changes
that act on real servers, what you checked live and where it is recorded (the spec's `quickstart.md`).
