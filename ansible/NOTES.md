# ansible/

The baseline of every app VPS: Docker, Grafana Alloy, database backups and the server entry in Coolify. Decisions:
`specs/3-ansible-agent-baseline/` (plan, research, label contract) and `specs/4-postgres-backups/` (backups).

## Running

```bash
cd ansible
export ANSIBLE_VAULT_PASSWORD_FILE=~/.config/ops-stack/vault-pass
uv run ansible-playbook baseline.yml -l demo   # one app
uv run ansible-playbook baseline.yml           # all apps
```

A new app, after `baseline.yml` (repository, DNS, Coolify, database, webhook, first deploy; always exactly one app).
The app is a Docker Compose application: `docker-compose.yml` in its repository with a service `web`. An app that
still builds from a Dockerfile is switched in place (no deletion); the repository must already have the file:

```bash
uv run ansible-playbook new-app.yml -l demo
```

- The password of `secrets.yml` (Ansible Vault) is in `~/.config/ops-stack/vault-pass` (0600, outside the
  repository). The SSH key `~/.ssh/id_ed25519_vps` has no passphrase. Operator's decision: a run asks for nothing.
- The Cloudflare token (`ops-stack new-app DNS`) expires 2027-12-14; only `new-app.yml` needs it.
- The Coolify token expires about 2027-01-13, the Grafana token `apps-vps-alloy` about 2027-12-14. When the first
  expires, only the playbooks stop; when the second expires, the VPSes stop sending logs, metrics and traces. Its
  access policy needs `metrics:write`, `logs:write` and `traces:write`.
- The Grafana stack may be shared with other monitoring. Apps have their own token, `job` values `vps` and `node`,
  and the `Apps` folder. Keep them apart.
- `-l <app>` picks the app. Names and addresses come from `terraform output -json apps` (through `inventory.sh`).
  Without `-l` a run covers every app.
- After every change in this directory: `./tests/offline.sh`.

## Files

- `baseline.yml`: servers, roles `docker`, `alloy`, `backup`, `db_monitor`, `coolify_server` (in this order).
- `new-app.yml`, role `new_app`: runs on the `ops-stack` machine, through APIs and `gh`. Over SSH it only reads
  whether the baseline installed the backup (`stat`, changes nothing). Resource names:
  `specs/9-app-template/data-model.md`. What an app must provide: `APP_CONTRACT.md` in the repository root.
- `tests/new-app.sh` and `tests/fakes/`: tests of `new-app.yml` against fake APIs, run by `offline.sh` (about 3 min).
- `tests/app-backup.sh`: test of `app-backup` on a real PostgreSQL 18. Needs root and Docker, so run it on a VPS
  (see its header). `offline.sh` does not run it.
- `roles/backup/`: WAL-G, `app-backup`, scripts for the database container (`files/`), systemd timers, the public GPG
  key (`files/backup-public.asc`). Contract: `specs/4-postgres-backups/contracts/`.
- `group_vars/all.yml`: pinned versions of Docker and Alloy (no secrets).
- `../ops-stack.yml` (outside Git, template `ops-stack.example.yml`): settings of the installation, i.e. the domain,
  the GitHub owner and the Grafana Cloud endpoints. Both playbooks load it through `vars_files`. Tests use
  `tests/ops-stack.test.yml`.
- `roles/alloy/templates/config.alloy.j2`: Alloy configuration (node, Traefik and PostgreSQL metrics, the journal,
  traces). `roles/alloy/tasks/delivery.yml`: proof of delivery.
- `roles/db_monitor/`: `app-db-monitor` and its timer (every 5 minutes) prepare the app database for monitoring: slow
  query log (500 ms, no parameter values), `pg_stat_statements` in the schema `monitoring`, the read-only role
  `monitor` (`pg_monitor`) and Alloy's address file `/etc/alloy/postgres-dsn`. Password in `/etc/app-db-monitor/`.
- `secrets.yml`: encrypted Vault, outside Git; change it with `ansible-vault edit`. Never read or decrypt it. Field
  names: `secrets.example.yml`.
- `pyproject.toml` and `uv.lock`: pinned `ansible-core` and `ansible-lint`.

## Rules and pitfalls

- App name = host name = `app` label = server name in Coolify. Renaming means a new server in Coolify and a new label
  in Grafana.
- Coolify has no agent on the VPS. It connects with the SSH key `coolify-app-servers` through the server entry. The
  role finds the entry by name, fixes its address and host key, and never creates a duplicate.
- A VPS rebuilt under the same IP has a new host key. Run `ssh-keygen -R <ip>` first, then the playbook. Do not turn
  host key checking off; the role sets the key in Coolify itself.
- Logs go through the `journald` driver (`daemon.json`), and Alloy reads only the journal. Alloy never gets the
  `docker` group or root, because the Docker socket is root.
- The container name changes on every deploy, so it goes into the entry's metadata. As a label it would create an
  unbounded number of streams.
- Container log `level` comes from the line (PostgreSQL, WAL-G, JSON `level`), not from stdout/stderr; the
  journald priority is only the fallback. Mapping and test samples: `specs/3-container-log-levels/contracts/log-levels.md`.
- Changing `daemon.json` restarts Docker. Only `live-restore: true` keeps the app's containers through that restart.
  Do not remove it.
- Metrics: host (`node`), the proxy (`traefik`) and PostgreSQL (`postgres`), no per-container metrics: one app per
  VPS, a limit of 1000 series (about 790 on `demo` with the app services). `pg_stat_statements` reports only the 20 statements with the most
  time, and none of the `monitor` and `postgres` roles.
- Traces: Alloy receives OTLP over HTTP on `169.254.77.1:4318`, an address on the dummy interface `otlp0`
  (`alloy_otlp_address`), and forwards to the Grafana Cloud OTLP gateway. App containers reach it through their
  network's gateway; it is not reachable from outside the host. `app-template` carries the address in its
  `Dockerfile`. Alloy sets `service.name` to the app name, whatever the app sends.
- `pg_stat_statements` must be loaded at server start. New databases get it from `new_app_postgres_conf`; for an
  older one `baseline.yml` restarts the database container once (`app-db-monitor restart`, under the app-backup
  lock). The extension lives in the schema `monitoring`, owned by `postgres`: `public` belongs to the app role.
- Statements the app sends with literal values (not `$1`) appear with those values in the slow query log and in
  `pg_stat_statements`' text only as placeholders. Drizzle and `pg` send parameters, so only `$1` is logged.
- Faro (browser telemetry) goes from the browser straight to Grafana Cloud. `new-app.yml -e faro_url=...` stores
  `FARO_URL` and `FARO_APP_NAME` in Coolify once; the Frontend app itself is created by hand (SETUP.md).
- Docker and Alloy versions change in `group_vars/all.yml`, then a run. Nothing updates on its own.
- The preflight stops the run for all hosts (`any_errors_fatal`) before anything changes on a VPS. An unknown app name
  and a missing Coolify stop before any change.
- The `alloy` role ends with a proof of delivery: it waits for accepted samples in Alloy's local `/metrics`. A wrong
  token stops the run instead of silently losing data.
- Logs reach Grafana unfiltered. Watch for data an app does not log on purpose: PostgreSQL errors with row values.
  The proxy access log holds client IP addresses and full request paths on purpose (ADR-0015).
- The proxy (Traefik) compose file is `roles/coolify_server/templates/proxy-compose.yml.j2`: Coolify's default plus
  metrics on `127.0.0.1:8082` and a JSON access log. The role stores it through the Coolify API and restarts the proxy
  only when the file on the VPS differs (a few seconds of failed requests). Never edit the file on the VPS: Coolify
  rewrites it from its database. After upgrading Coolify, compare the template with its new default
  (`generateDefaultProxyConfiguration`) and the Traefik image.
- Never set `ANSIBLE_KEEP_REMOTE_FILES`: the Coolify token would stay in temporary files.
- Apps without `network_mode: host`: otherwise they could reach Alloy's panel on `127.0.0.1:12345`.
- The dashboard `grafana/app-dashboard.json` is imported by hand (Dashboards > New > Import, overwrite) after every
  change. It works on the labels from
  `specs/3-ansible-agent-baseline/contracts/telemetry-labels.md`. Changing a label means changing the dashboard.
- Coolify itself starts a `coolify-sentinel` container on the VPS (charts in the panel) and has no switch for it;
  deleted, it comes back. It cannot reach the Coolify panel, so it only logs errors. Alloy drops its logs.
- `new-app.yml` deletes nothing and checks everything before its first write. Add new checks to `preflight.yml`.
- Compose application (`roles/new_app/defaults`: file, service `web`, port 3000): Coolify rejects `domains` for it, sets
  `ports_exposes` itself and takes healthchecks from the compose file. It stores the address without the port (the port
  is hidden in `domain_port_overrides`) and takes `docker_compose_domains` by PATCH only after it has read the compose
  file, which happens at deploy time. So a switch is: PATCH build pack, deploy, PATCH address, deploy. A run cut off
  after the address was set but before the last deployment succeeds on rerun without deploying: deploy from the panel.
  An application with another build pack, file or address is refused, never overwritten.
- Superuser `postgres`: its password is drawn by Coolify and nobody knows it (the token has no `read:sensitive`).
  Ansible never sets it. Role `app`: its password is drawn by Ansible and stored in Coolify (`APP_DB_PASSWORD`,
  `DATABASE_URL`). It changes only before the database's first start, because the role script runs once then.
- When `new-app.yml` stores a new `DATABASE_URL` (a new database), it deploys the app again: Coolify hands variables
  to the container only at deploy time.
- Start the database through `POST /deploy`: `/databases/<uuid>/start` does not record `started_at`, and the playbook
  would not know the database already ran.
- A new application in Coolify has a new webhook secret. Disable the old hook on GitHub first, otherwise every push
  would be rejected silently.
- The fakes describe Coolify 4.7.10. After upgrading Coolify, check them against its new source code.
- Backups, pitfalls:
  - `/opt/app-backup` is `root:root 0700`. The database container sees only `mount/`, as `/opt/app-backup`. Uid 999
    (Postgres inside the container) must not belong to any host user: the `alloy` role moves `alloy` to uid
    `alloy_uid` (64990), because the package takes the first free one, often 999. The same uid can read the
    container's processes.
  - Data in B2 may come from an attacker. `app-backup restore*` never brings the private key together with Postgres
    or `pg_restore`, and the restored database starts with `--network none`. Do not change that without a new
    security review; `tests/app-backup.sh`, section 9b, checks a hostile dump and a hostile configuration.
  - WAL-G is pinned to 3.0.9 (`group_vars/all.yml`, SHA-256). From 3.0.10 on, base backups to B2 fail
    ([wal-g#2874](https://github.com/wal-g/wal-g/issues/2874)). Do not upgrade without testing.
  - The VPS's B2 key never gets `deleteFiles` or bucket settings. `offline.sh` checks that
    `terraform/modules/app-backup/main.tf` grants nothing with `delete`.
  - Replace files in `mount/`, never the directory: it is mounted into the running database. Changing `walg`,
    `archive-wal` or `walg.env` needs no database restart, because the scripts are read on every call.
    `init-app-role.sh` runs only on the database's first start.
  - Changing the database image (`new_app_postgres_image`) requires checking WAL-G with the new image and
    `tests/app-backup.sh` with `PG_IMAGE`.
  - A database created before backups cannot be converted: it has no mount, and `postgres_conf` and the role script
    act only on the first start. The `new-app.yml` preflight refuses it.
  - Ansible does not know the superuser password. `app-backup promote` takes it from the live container's variables.
  - `baseline.yml` takes the app's B2 key from `terraform output -json backups`. Without `terraform apply` the run
    does not start.
  - The schedule runs on the VPS (systemd timer), never in Coolify: backups must not depend on `ops-stack`.
