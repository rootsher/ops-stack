# Rebuilding from zero

The full order, from an empty machine to a running app. **By hand** marks a step in a web panel or one that needs
`sudo`; everything else is a command from this repository. Details and checks for every stage are in the
`quickstart.md` files linked below (in Polish).

## Backup of ops-stack

`backup/ops-backup` sends an encrypted dump of the Coolify database to Backblaze B2 (bucket `<prefix>-ops-stack`)
every day. Nothing else: no keys are in that backup. App databases have their own backups on their VPSes, see
[Restoring an app database](#restoring-an-app-database). The Terraform state (`terraform/`) lives in B2 and needs no
separate backup, see step 9 below.

**Keep in KeePassXC:**

| What | From | Without it |
|---|---|---|
| backup password | shown once by `setup` | the backup cannot be opened |
| Coolify `APP_KEY` (including `base64:`) | `sudo grep ^APP_KEY= coolify/.env` | secrets in the restored database cannot be read |
| SSH key to the VPSes | attachment `~/.ssh/id_ed25519_vps` | Ansible cannot log in to existing VPSes |
| private GPG key `app-backup-private.asc` | attachment, step 10 below | no app database backup can be opened |
| Backblaze login with 2FA codes | B2 account | no access to the backups |

One GPG key serves all apps. Nothing has to be kept per app.

The `.kdbx` file needs a copy off this machine. Everything else is created again in the web panels after a failure:
the B2 key, the Hetzner, Cloudflare, Grafana and Coolify tokens, the Vault password and the tunnel.

| Command | What it does |
|---|---|
| `sudo backup/ops-backup setup` | connects to B2 (asks only the first time), installs the daily timer, takes a backup and a test restore |
| `sudo backup/ops-backup restore` | new machine: restores the database with `APP_KEY` and starts Coolify |
| `sudo ops-backup run` | a backup now, e.g. after adding an app |
| `sudo ops-backup drill` | restores the latest backup into a temporary database and checks that the `APP_KEY` pasted from KeePassXC fits it |
| `sudo ops-backup list` | list of backups (14 daily, 12 monthly) |

Before `setup`, **by hand** in Backblaze: a private bucket for this backup only, and a `Read and Write` key limited to
that bucket. That key must never reach a VPS.

A day when the machine was off is caught up after it starts. When no backup succeeds for 3 days, an alert goes to
Grafana. After changing the script in the repository, run `setup` again: the timer uses the copy in `/usr/local/sbin`.

Undo: `sudo systemctl disable --now ops-backup.timer`, then remove `/etc/ops-backup`, `/var/lib/ops-backup`,
`/usr/local/sbin/ops-backup` and `/etc/systemd/system/ops-backup.*`.

## New machine, with a backup

1. Install Docker ([#2, step 0](specs/2-coolify-cloudflare-tunnel/quickstart.md)), `terraform`, `uv`, `gh`, `jq`;
   `gh auth login`; clone the repository.
2. Create a new Backblaze key for the bucket `<prefix>-ops-stack`. Then `sudo backup/ops-backup restore` and paste the
   key, the backup password and `APP_KEY`.
3. Firewall rule for containers ([#2, step 2.5](specs/2-coolify-cloudflare-tunnel/quickstart.md)).
4. Save the SSH key from KeePassXC as `~/.ssh/id_ed25519_vps` (mode `0600`).
5. From the order below, do steps 1 (`ops-stack.yml` only), 3 (tunnel), 4 and 5 (new tokens only), 6 (new Vault
   password and `secrets.yml`), 8 (new Hetzner token) and 9 (B2 keys, `backend.hcl` and `terraform init` only; the
   state bucket already exists). Then `terraform -chdir=terraform plan` should show no changes. Existing servers need
   no import.
6. `baseline.yml` for all apps, so the VPSes get the new Grafana token.
7. App databases: [Restoring an app database](#restoring-an-app-database), only for apps with data.

The rest of this file is about setting everything up from zero, without a backup.

**Note:** without the restored Coolify database, do not run `new-app.yml` for an existing app with data. It would
create a new, empty database; the old one stays on the VPS, but the app would not use it. An empty database is not a
restore: see [Restoring an app database](#restoring-an-app-database).

## Setup order

1. **Tools**: `terraform`, `uv`, `gh`, `jq`, Docker through `sudo`
   ([#2, step 0](specs/2-coolify-cloudflare-tunnel/quickstart.md)). **By hand:** `gh auth login`.
   **Settings of this installation** (outside Git, no secrets): `cp ops-stack.example.yml ops-stack.yml` and fill in
   the domain, the GitHub owner of the repositories and the Grafana Cloud endpoints (step 5). Keep a copy next to the
   `.kdbx`.
2. **Coolify** ([#2, step 2](specs/2-coolify-cloudflare-tunnel/quickstart.md)): `coolify/init-env.sh`, then start it
   with `sudo docker compose up -d`.
   **By hand in the panel** `http://coolify.localhost:8000`:
   - the admin account and 2FA within 10 minutes of the start,
   - a firewall rule that keeps containers away from this machine's SSH (`sudo`, in the same step),
   - the ED25519 key `coolify-app-servers` (Keys & Tokens -> Private Keys),
   - the API turned on and a token with `read`, `write`, `deploy`.
3. **Webhook tunnel** ([#2, step 4](specs/2-coolify-cloudflare-tunnel/quickstart.md)).
   **By hand:** `cloudflared tunnel login`, create the tunnel and the route `hooks.<domain>`. Then delete
   `~/.cloudflared/cert.pem` **and** the token `Cloudflare Tunnel API Token...` in Cloudflare -> My Profile ->
   API Tokens. The login creates it on its own, it has broad rights, and the running tunnel does not use it.
4. **Cloudflare, by hand:** set SSL/TLS of the zone to "Full (strict)" and create the DNS token (table below).
5. **Grafana Cloud, by hand:** an access policy with `metrics:write`, `logs:write` and `traces:write` and its token in
   `ansible/secrets.yml`; the Prometheus, Loki and OTLP endpoints and user ids in `ops-stack.yml` (OTLP: Connections >
   OpenTelemetry, the user is the stack id) ([#3, step 2](specs/3-ansible-agent-baseline/quickstart.md)); import
   `grafana/app-dashboard.json` (Dashboards > New > Import, again after every change of the file; the queue, job and
   WebSocket panels come with the file).
6. **Ansible secrets** ([#3, step 2](specs/3-ansible-agent-baseline/quickstart.md)): the key
   `~/.ssh/id_ed25519_vps`, the Vault password and `ansible/secrets.yml`. Field names: `ansible/secrets.example.yml`.
7. **GitHub, once:** mark the `app-template` repository as a template and allow access to the shared CI:
   ```bash
   gh api -X PATCH repos/<owner>/app-template -F is_template=true
   gh api -X PUT repos/<owner>/ops-stack/actions/permissions/access -f access_level=user
   ```
   From then on, workflows of every repository of the owner can read the committed files of `ops-stack`. So never
   commit secrets here, not even while the repository is private.
8. **Hetzner, by hand:** a project and an API token (Read & Write), set as `hcloud_token`.
   `terraform/terraform.tfvars` following `terraform.tfvars.example`.
9. **Backblaze B2, once** ([#4, step 1](specs/4-postgres-backups/quickstart.md)):
   - **By hand in the panel:** the key `terraform-admin` (all buckets, `Read and Write`), set as `b2_key_id` and
     `b2_key` in `terraform/terraform.tfvars`. This key never reaches a VPS.
   - The bucket name prefix (B2 bucket names are global): `b2_bucket_prefix` in `terraform/terraform.tfvars`.
   - With the `terraform-admin` key, through `uvx b2`: a private bucket `<prefix>-terraform-state` and a key
     `terraform-state` for that bucket only. The secret goes straight into `~/.config/ops-stack/b2-credentials`
     (0600), never to the screen.
   - The name of that bucket in `terraform/backend.hcl` (template: `backend.hcl.example`, outside Git), then
     `terraform -chdir=terraform init -backend-config=backend.hcl`.
   - Backup audit on GitHub: repository secrets `B2_AUDIT_KEY_ID` and `B2_AUDIT_KEY` from
     `terraform output -json backup_audit_key`, and `B2_BUCKET_PREFIX` (the prefix alone). Pass the values to
     `gh secret set` through stdin, never on the screen.
10. **GPG key pair for app backups, once.** Generated in RAM, without a passphrase and without an expiry date. A new
    pair while backups exist means only the old key opens the old backups. Run from the repository root:
    ```bash
    export GNUPGHOME=$(mktemp -d -p /dev/shm gnupg.XXXXXX)
    gpg --batch --passphrase '' --quick-gen-key 'ops-stack app backups' rsa4096 encr never
    gpg --armor --export > ansible/roles/backup/files/backup-public.asc
    (umask 077; gpg --batch --armor --export-secret-keys > /dev/shm/app-backup-private.asc)
    ```
    - **By hand:** attach `/dev/shm/app-backup-private.asc` in KeePassXC as `app-backup-private.asc`.
    - Then remove the copies from RAM: `rm -rf "$GNUPGHOME" /dev/shm/app-backup-private.asc; unset GNUPGHOME`.
    - Commit the public `ansible/roles/backup/files/backup-public.asc`. Never the private one.
11. **Every app.** `apply` creates the bucket `<prefix>-app-<name>` and a key for the VPS. `baseline.yml` must run
    before `new-app.yml`:
    ```bash
    # add the app to terraform/terraform.tfvars
    terraform -chdir=terraform apply
    cd ansible && export ANSIBLE_VAULT_PASSWORD_FILE=~/.config/ops-stack/vault-pass
    uv run ansible-playbook baseline.yml -l <name>
    uv run ansible-playbook new-app.yml -l <name>
    ```

    `baseline.yml` also installs the deploy placeholder (the 503 page at the app address while its services are
    replaced) and the queue statistics for pg-boss (`monitoring.pgboss_stats()` in the app database, and the Alloy
    query that reads it). `new-app.yml` creates the app as a Docker Compose application: the repository created from
    the template has `docker-compose.yml` with the service `web`, and that is all the platform reads from it.

    Browser telemetry (Faro), optional, by hand: Grafana > Frontend > Create new, name `<name>`, allowed origin
    `https://<name>-app.<domain>`, session replay off. Copy the `url` from the snippet it shows, then
    `uv run ansible-playbook new-app.yml -l <name> -e faro_url=<url>`. The app sends from its next deploy.

    An interrupted run can simply be repeated. If it was killed half-way, remove the key from memory:
    `rm -rf /dev/shm/new-app-*`.

## Switching an existing app to compose

An app deployed before issue #11 is one container built from its `Dockerfile` (Coolify build pack `dockerfile`). It
moves to the compose layout in place: the database, the variables, the webhook and the backups stay. It is done once
per app, and running it again changes nothing.

1. **In the app's repository**, on `main`: add `docker-compose.yml` with the service `web` (contract:
   [APP_CONTRACT.md](APP_CONTRACT.md#moving-an-existing-app-in)). Push. The file must be on `main` before the switch,
   because `new-app.yml` checks it there. Until the switch, that push still deploys the old way.
2. **Baseline:** `uv run ansible-playbook baseline.yml -l <name>`. It installs the placeholder and the queue statistics
   (the statistics appear on the dashboard within a few minutes).
3. **Switch:** `uv run ansible-playbook new-app.yml -l <name>`. It sets the build pack to compose, deploys, sets the
   domain on `web` only, and deploys again. Measured on `demo`: the app address answered the placeholder for about
   3 minutes 20 seconds, once. If the run stops after the domain was set but before the last deploy, deploy from the
   Coolify panel and run the playbook again.
4. **Check:** `curl -sI https://<name>-app.<domain>/api/ready` answers 200. On the VPS, the containers of the app are
   listed by `docker ps` (over `ssh -i ~/.ssh/id_ed25519_vps root@<ip>`): `web`, `next`, `worker` and `realtime` in
   the template. The queue panels of the dashboard show the worker.
5. **Again:** `uv run ansible-playbook new-app.yml -l <name>` ends with `changed=0`.

`new-app.yml` refuses and changes nothing when the app has another build pack or domain, or the repository on `main`
has no `docker-compose.yml` with `web`. There is no playbook step back to the single-container layout.

## Removing or rebuilding a VPS

A DNS record that points at a released IP address lets the address's next owner serve content under our domain. So
the record goes first:

- **Removing an app:** 1) the `<name>-app` record in Cloudflare, 2) the webhook and the deploy key in the repository,
  3) the `app-<name>` project, the key and the server in Coolify, 4)
  `terraform state rm 'module.backup["<name>"].b2_bucket.this'` (the bucket has `prevent_destroy`, and the backups
  should stay), 5) the entry in `terraform.tfvars` and `terraform apply`. The database backups stay in B2; from then
  on the bucket is managed by hand.
- **Rebuilding a server** (`terraform apply -replace`): remove the record before `apply`, then `baseline.yml` and
  `new-app.yml`, which creates it with the new address. Database data comes back from B2, see
  [Restoring an app database](#restoring-an-app-database).

## Restoring an app database

Backups: restore to any moment of the last 14 days (PITR) and full weekly dumps kept 12 months (LTR). The database is
backed up, not files inside the app container. The `app-backup` commands and their rules:
[contract](specs/4-postgres-backups/contracts/app-backup-cli.md) (in Polish).

Every restore needs the private key from KeePassXC. On the operator's machine the file exists only in `/dev/shm` and
is removed after use:

```bash
# KeePassXC: attachment app-backup-private.asc -> /dev/shm/app-backup-private.asc
ssh -i ~/.ssh/id_ed25519_vps root@<ip> app-backup restore '2026-10-08 09:30:00' < /dev/shm/app-backup-private.asc
rm -f /dev/shm/app-backup-private.asc
```

- Time in UTC, `YYYY-MM-DD HH:MM:SS`, or with an explicit zone, e.g. `'2026-10-08 10:30:00+01'`.
- `restore` uses the base backup taken before that moment. It reaches about 14 days back. Older data: a dump
  (`restore-dump`).
- `restore` and `restore-dump` only prepare a database next to the live one. The live one keeps running until
  `promote`.
- Always in this order: check the data in the restored database as `app`, not as a superuser
  (`docker exec -it app-backup-restore psql -U app app`; functions and views in the database belong to the app),
  then `app-backup promote` (swap) or `app-backup discard` (throw away). `promote` needs no key.

### Wrong data

1. Find the time just before the mistake (UTC).
2. `restore '<time>'` with the key, as above.
3. Check the data. If it is wrong, `discard`.
4. `promote`. The live database stops for the swap. Later changes stay in the volume `app-backup-before-<time>`;
   nothing deletes them. `DATABASE_URL` stays valid.
5. Remove that volume by hand (`docker volume rm`) when it is no longer needed. Nothing removes it automatically.

### An old state (weekly dump)

1. `ssh ... root@<ip> app-backup list`: under `cluster <id>` are the base backups and dumps. A dump is a line
   `dump <name>`.
2. `restore-dump <name> < key`, with the name without the `dump ` prefix. The database is created next to the live
   one.
3. Check, then `promote` or `discard`. A dump holds the data of the moment it was taken, not of any moment.

### Lost VPS

1. Remove the old DNS record, as in [removing or rebuilding a VPS](#removing-or-rebuilding-a-vps). Rebuild the server:
   `terraform -chdir=terraform apply -replace='module.app["<name>"].hcloud_server.this'`. If the server no longer
   exists, `apply` without `-replace` is enough. Show the plan to the operator before `apply`.
2. If the IP address was reused: `ssh-keygen -R <ip>`.
3. `baseline.yml -l <name>`. It installs the backup with the same B2 key (kept in the Terraform state).
4. `new-app.yml -l <name>`. What it does depends on Coolify:
   - The database entry exists in Coolify: the database starts with the existing passwords. `DATABASE_URL` stays
     valid. The database is empty.
   - There is no database entry: a new empty database is created with new passwords, and `DATABASE_URL` is written
     again.
   - `new-app.yml` refuses and changes nothing when: `DATABASE_URL` exists but Coolify has no database (delete
     `DATABASE_URL` in the panel and run it again); the database already ran without the `/opt/app-backup` mount (a
     database from before backups); the VPS lacks the backup or SSH does not work (run `baseline.yml` first). The
     checks are in `ansible/roles/new_app/tasks/preflight.yml`.
5. Find the cluster id from before the failure: `ssh ... root@<ip> app-backup list`. The new empty database has its
   own, newer id.
6. `restore latest --from <id> < key` (everything that reached B2) or `restore '<time>' --from <id>`, check the data,
   `promote`. The app may already have written something into the empty database. `promote` replaces it; the old data
   stays in the volume `app-backup-before-<time>`.

### Compromised VPS

A signal from outside: the `backup-audit` workflow (GitHub Actions, every 6 hours) fails, and GitHub sends an e-mail,
when a file in the bucket was hidden earlier than the rules would hide it, overwritten with other content, or when
backups stopped.

The VPS's B2 key can only list, read and write files in the app's bucket. It cannot delete a backup for good. It can,
however, hide or overwrite a file, and also **add a forged backup** (the public key is on the VPS). B2 deletes hidden
files after 14 days, so **you have 14 days to bring them back**. The order matters:

1. Find the earliest possible moment of the compromise (T0, UTC). Everything that appeared in the bucket later is
   untrusted.
2. Replace the VPS key. The old key is deleted by this `apply`, so the attacker loses access to B2:
   ```bash
   terraform -chdir=terraform apply -replace='module.backup["<name>"].b2_application_key.vps'
   ```
   The plan should show this one `replace` only.
3. Bring back files in the bucket `<prefix>-app-<name>` with the `terraform-admin` key (B2 panel, "Browse Files" with
   all versions shown). A hidden file: delete its hide marker. An overwritten file: delete the newest version, and the
   previous one is current again. This applies to versions created after T0. Verified on 2026-12-13, see
   [quickstart, step 6](specs/4-postgres-backups/quickstart.md).
4. Rebuild the server as for a [lost VPS](#lost-vps) (`baseline.yml` gives it the new key). **Never restore the
   database on the compromised server**: the private key would be in its memory.
5. Restore the database to a moment **before T0** (`restore '<time before T0>'`) or from a dump taken before T0.
   `app-backup` never lets the private key meet the restored data, and the restored database starts without network,
   but data picked from after T0 may be planted. `promote` takes the server configuration from the live database, not
   from the backup.
6. The GPG private key is not on the VPS, so a compromised server cannot read old backups. If the private key was ever
   on a compromised server, the backups of all apps are no longer confidential (one key pair). Replacing the pair
   needs a separate decision.

## Tokens

| Token | Rights | Where it lives | Expires | When it expires |
|---|---|---|---|---|
| Coolify API | `read`, `write`, `deploy` | `ansible/secrets.yml` | about 2027-01-13 | the playbooks stop working |
| Cloudflare `ops-stack new-app DNS` | `Zone > DNS > Edit`, the installation's zone only | `ansible/secrets.yml` | 2027-12-14 | `new-app.yml` stops working |
| Grafana `apps-vps-alloy` | `metrics:write`, `logs:write`, `traces:write` | `ansible/secrets.yml` and the VPSes | about 2027-12-14 | the VPSes stop sending logs, metrics and traces |
| Hetzner API | Read & Write | `terraform/terraform.tfvars` | as set in the panel | Terraform stops working |
| B2 `terraform-admin` | all buckets, `Read and Write` | `terraform/terraform.tfvars` | never | Terraform stops working; never on a VPS |
| B2 `terraform-state` | `<prefix>-terraform-state` only: list, read, write (no delete) | `~/.config/ops-stack/b2-credentials` | never | `terraform` and `inventory.sh` stop working |
| B2 `backup-audit` | all buckets: list names and versions only | repository secrets `B2_AUDIT_KEY_ID`, `B2_AUDIT_KEY` (from `terraform output backup_audit_key`) | never | the backup audit (`backup-audit.yml`) fails |
| B2 `app-<name>-vps` | `<prefix>-app-<name>` only: list, read, write (no delete) | Terraform state, `/opt/app-backup/mount/walg.env` on the VPS | never | that app's backup reports `reason=storage` |
| GitHub `gh` | the operator's login | keyring | n/a | `new-app.yml` stops working |

Replacing a token: create a new one, `uv run ansible-vault edit secrets.yml`, delete the old one in the panel. After
replacing the Grafana token, run `baseline.yml` for all apps. The VPS's B2 key is replaced as for a
[compromised VPS](#compromised-vps).
