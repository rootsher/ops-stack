# coolify/

Coolify (the deploy orchestrator) and the Cloudflare Tunnel for GitHub webhooks. Full context:
`specs/2-coolify-cloudflare-tunnel/` (plan, research, endpoint contract). Running and checking it step by step:
`quickstart.md` in that spec folder.

## Files

- `compose.yaml`: Coolify + Postgres + Redis. `compose.tunnel.yaml`: `cloudflared`, turned on through `COMPOSE_FILE`
  in `.env` only once a domain and a tunnel exist.
- `cloudflared.yml`: tunnel routes. One exact webhook path, everything else 404.
- `init-env.sh`: generates `.env` once. `host/daemon.json`: Docker settings of the host.
- `tests/config.sh`: offline; run it after every change in this directory.
  `tests/webhook-signature.sh`: against a running Coolify; a valid signature triggers a real deploy.

## Rules and pitfalls

- `.env` belongs to root: `APP_KEY` and the database password are enough to read the SSH keys to the VPSes. Do not
  read it and do not change its owner back.
- Docker only through `sudo`. Never add the user to the `docker` group (that is root without a password).
- Every port must carry the `127.0.0.1:` prefix. Docker's ports bypass the usual firewalld rules.
- With firewalld, containers reach the host through the `docker` zone (ACCEPT), bypassing the host's other zones. A
  `drop` rule for the host's own address in the `docker` zone protects sshd; do not remove it.
- Do not mount the Docker socket and do not run Coolify's official installer: it runs as root, changes `daemon.json`
  and adds an SSH key to root. The `localhost` server in the panel is unreachable on purpose, because apps are
  deployed to VPSes only.
- `docker compose down -v` deletes the database and the SSH keys. Losing `APP_KEY` from `.env` makes the secrets in
  the database unreadable.
- Every new path in `cloudflared.yml` exposes another part of Coolify to the internet. The panel, which holds root
  SSH keys to the VPSes, must never go out through the tunnel.
- Any other `cloudflared` service on the host is a separate tunnel. Leave it alone.
- GitHub's "ping" is green even with a wrong secret. Only a push proves the webhook works.
- Images are pinned by digest and `AUTOUPDATE=false`. Upgrading means changing the tag and digest in the repository,
  after checking `docker-compose.prod.yml` of the new Coolify tag.
