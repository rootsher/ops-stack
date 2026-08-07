#!/usr/bin/env bash
# Offline configuration checks for the Coolify stack. No Docker needed.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CDIR="$(cd "$HERE/.." && pwd)"
REPO="$(git -C "$CDIR" rev-parse --show-toplevel)"
REL="$(realpath --relative-to="$REPO" "$CDIR")"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FAILS=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1${2:+: $2}"; FAILS=$((FAILS + 1)); }

# ---- compose checks (python3 + PyYAML) ----
py_out="$(python3 - "$CDIR" <<'PY' || true
import re, sys, os, yaml
cdir = sys.argv[1]
files = ["compose.yaml", "compose.tunnel.yaml"]
SECRET = re.compile(r"(PASSWORD|KEY|SECRET|TOKEN)", re.I)
res = []
def r(ok, name, why=""):
    res.append(("PASS " if ok else "FAIL ") + name + (": " + why if (why and not ok) else ""))

docs = {}
for f in files:
    p = os.path.join(cdir, f)
    if not os.path.isfile(p):
        r(False, f + " exists", "missing")
        continue
    try:
        docs[f] = yaml.safe_load(open(p)) or {}
    except Exception as e:
        r(False, f + " parses", str(e))

def default_sub(s):
    return re.sub(r"\$\{[^}:?-]+(?::?-([^}]*))?\}", lambda m: m.group(1) or "", str(s))

bad_bind, bad_pub, hostports, extra = [], [], [], []
bad_host, bad_priv, bad_sock, bad_img, bad_sec = [], [], [], [], []
for f, d in docs.items():
    raw = open(os.path.join(cdir, f)).read()
    for m in re.finditer(r"\$\{([A-Za-z0-9_]+)([^}]*)\}", raw):
        if SECRET.search(m.group(1)) and not m.group(2).startswith(":?"):
            bad_sec.append(f"{f}:{m.group(0)}")
    for name, svc in (d.get("services") or {}).items():
        tag = f"{f}:{name}"
        img = svc.get("image", "")
        if not re.search(r"@sha256:[0-9a-f]{64}$", str(img)):
            bad_img.append(f"{tag}={img or 'no image'}")
        if str(svc.get("network_mode", "")).lower() == "host":
            bad_host.append(tag)
        if svc.get("privileged") in (True, "true"):
            bad_priv.append(tag)
        for v in svc.get("volumes") or []:
            src = v.get("source", "") + " " + v.get("target", "") if isinstance(v, dict) else str(v)
            if "docker.sock" in src:
                bad_sock.append(tag)
        env = svc.get("environment") or {}
        items = []
        if isinstance(env, dict):
            items = [(k, "" if v is None else str(v)) for k, v in env.items()]
        else:
            for e in env:
                k, _, v = str(e).partition("=")
                items.append((k, v))
        for k, v in items:
            if SECRET.search(k) and not re.fullmatch(r"\$\{[A-Za-z0-9_]+:\?[^}]*\}", v):
                bad_sec.append(f"{tag}:{k}")
        ports = svc.get("ports") or []
        if ports and name != "coolify":
            extra.append(tag)
        for p in ports:
            if isinstance(p, dict):
                ip, host = str(p.get("host_ip", "")), default_sub(p.get("published", ""))
            else:
                s = default_sub(p).split("/")[0]
                parts = s.split(":")
                if len(parts) == 3:
                    ip, host = parts[0], parts[1]
                elif len(parts) == 2:
                    ip, host = "", parts[0]
                else:
                    ip, host = "", ""
            if ip != "127.0.0.1":
                bad_bind.append(f"{tag}:{p}")
            if str(host).isdigit():
                hostports.append(int(host))
            else:
                bad_pub.append(f"{tag}:{p}")

if len(docs) == len(files):
    r(not bad_bind, "all published ports bound to 127.0.0.1", ", ".join(bad_bind))
    r(not extra, "only the coolify service publishes ports", ", ".join(extra))
    r(not bad_pub and sorted(hostports) == [6001, 6002, 8000],
      "host ports are exactly 8000, 6001, 6002", f"got {sorted(hostports)} {bad_pub}")
    r(not bad_host, "no host network mode", ", ".join(bad_host))
    r(not bad_priv, "no privileged containers", ", ".join(bad_priv))
    r(not bad_sock, "no docker.sock mount", ", ".join(bad_sock))
    r(not bad_img, "all images pinned with @sha256 digest", ", ".join(bad_img))
    r(not bad_sec, "secret variables use ${VAR:?...}", ", ".join(bad_sec))
print("\n".join(res))
PY
)"
while IFS= read -r line; do
  [ -z "$line" ] && continue
  echo "$line"
  case "$line" in FAIL*) FAILS=$((FAILS + 1)) ;; esac
done <<<"$py_out"
[ -z "$py_out" ] && fail "compose checks" "python produced no output"

# ---- git ignore state ----
ignored() { git -C "$REPO" check-ignore -q -- "$REL/$1"; }
tracked() { git -C "$REPO" ls-files --error-unmatch -- "$REL/$1" >/dev/null 2>&1; }
for f in .env .env.abc123 tunnel-credentials.json 8c1f0f5e-0000-4000-8000-000000000000.json; do
  if ignored "$f"; then pass "$f is git-ignored"; else fail "$f is git-ignored"; fi
  if tracked "$f"; then fail "$f is untracked" "tracked"; else pass "$f is untracked"; fi
done
for f in .env.example host/daemon.json; do
  if ignored "$f"; then fail "$f is not ignored"; else pass "$f is not ignored"; fi
done

# ---- daemon.json ----
DJ="$CDIR/host/daemon.json"
if [ -f "$DJ" ] && jq -e '.ip == "127.0.0.1"' "$DJ" >/dev/null 2>&1; then pass "daemon.json ip is 127.0.0.1"; else fail "daemon.json ip is 127.0.0.1"; fi
if jq -e '.["default-network-opts"].bridge["com.docker.network.bridge.host_binding_ipv4"] == "127.0.0.1"' "$DJ" >/dev/null 2>&1; then pass "daemon.json binds Compose networks to 127.0.0.1"; else fail "daemon.json binds Compose networks to 127.0.0.1"; fi
# Fedora's docker.service passes --selinux-enabled; the same key in the file stops dockerd.
if jq -e 'has("selinux-enabled") | not' "$DJ" >/dev/null 2>&1; then pass "daemon.json does not repeat selinux-enabled"; else fail "daemon.json does not repeat selinux-enabled"; fi

# ---- tunnel bind mounts ----
if python3 - "$CDIR/compose.tunnel.yaml" <<'PY'
import sys, yaml
v = yaml.safe_load(open(sys.argv[1]))["services"]["cloudflared"]["volumes"]
ok = v and all(isinstance(m, str) and {"ro", "z"} <= set(m.rsplit(":", 1)[1].split(",")) for m in v)
sys.exit(0 if ok else 1)
PY
then pass "tunnel mounts are read-only with SELinux label"; else fail "tunnel mounts are read-only with SELinux label"; fi

# ---- network separation ----
if python3 - "$CDIR/compose.yaml" "$CDIR/compose.tunnel.yaml" <<'PY'
import sys, yaml
c, t = (yaml.safe_load(open(p)) for p in sys.argv[1:])
s = c["services"]
ok = (c["networks"]["backend"].get("internal") is True
      and s["coolify-db"]["networks"] == ["backend"] and s["coolify-redis"]["networks"] == ["backend"]
      and "backend" not in (t["services"]["cloudflared"].get("networks") or []))
sys.exit(0 if ok else 1)
PY
then pass "database and Redis are isolated from cloudflared"; else fail "database and Redis are isolated from cloudflared"; fi

# ---- init-env.sh in a temp copy ----
secret_vals() { # file -> "KEY=VALUE" lines for secret-like keys with non-empty value
  grep -E '^[A-Za-z0-9_]*(PASSWORD|KEY|SECRET|TOKEN)[A-Za-z0-9_]*=.+' "$1" || true
}
mkcopy() {
  local d="$1"
  mkdir -p "$d"
  cp "$CDIR/init-env.sh" "$d/"
}
if [ -f "$CDIR/init-env.sh" ]; then
  A="$TMP/a/coolify"; B="$TMP/b/coolify"
  mkcopy "$A"; mkcopy "$B"
  out1="$(cd / && bash "$A/init-env.sh" 2>&1)" && rc1=0 || rc1=$?
  if [ "$rc1" -eq 0 ] && [ -f "$A/.env" ]; then pass "init-env.sh creates .env next to itself"; else fail "init-env.sh creates .env next to itself" "rc=$rc1"; fi
  if [ -f "$A/.env" ]; then
    mode="$(stat -c %a "$A/.env")"
    if [ "$mode" = "600" ]; then pass ".env mode is 0600"; else fail ".env mode is 0600" "got $mode"; fi
    sum1="$(sha256sum "$A/.env" | cut -d' ' -f1)"
    out2="$(cd / && bash "$A/init-env.sh" 2>&1)" && rc2=0 || rc2=$?
    if [ "$rc2" -ne 0 ]; then pass "second init-env.sh run fails"; else fail "second init-env.sh run fails" "rc=0"; fi
    if [ "$(sha256sum "$A/.env" | cut -d' ' -f1)" = "$sum1" ]; then pass "second run leaves .env unchanged"; else fail "second run leaves .env unchanged"; fi
    leak=""
    while IFS='=' read -r k v; do
      [ "${#v}" -ge 8 ] || continue
      case "$out1
$out2" in *"$v"*) leak="$leak $k" ;; esac
    done < <(secret_vals "$A/.env")
    if [ -z "$leak" ]; then pass "init-env.sh prints no secret values"; else fail "init-env.sh prints no secret values" "leaked:$leak"; fi
    if [ -n "$(secret_vals "$A/.env")" ]; then pass ".env contains generated secrets"; else fail ".env contains generated secrets" "no secret-like keys with values"; fi
    (cd / && bash "$B/init-env.sh" >/dev/null 2>&1) || true
    if [ -f "$B/.env" ]; then
      same=""
      while IFS='=' read -r k v; do
        if grep -qxF -- "$k=$v" "$B/.env"; then same="$same $k"; fi
      done < <(secret_vals "$A/.env")
      if [ -z "$same" ]; then pass "two fresh runs give different secrets"; else fail "two fresh runs give different secrets" "identical:$same"; fi
    else
      fail "two fresh runs give different secrets" "second fresh run created no .env"
    fi
  fi
else
  for n in "init-env.sh creates .env next to itself" ".env mode is 0600" "second init-env.sh run fails" \
           "second run leaves .env unchanged" "init-env.sh prints no secret values" "two fresh runs give different secrets"; do
    fail "$n" "init-env.sh missing"
  done
fi

# ---- cloudflared ingress ----
CF="$CDIR/cloudflared.yml"
if [ ! -f "$CF" ]; then
  fail "cloudflared.yml exists" "missing"
elif ! command -v cloudflared >/dev/null; then
  fail "cloudflared available" "not installed"
else
  cfd() { HOME="$TMP" cloudflared tunnel --config "$CF" "$@" 2>&1; }
  if cfd ingress validate >/dev/null; then pass "cloudflared ingress validate"; else fail "cloudflared ingress validate"; fi
  if grep -Eiq '^[[:space:]-]*hostname[[:space:]]*:' "$CF"; then fail "no hostname committed in cloudflared.yml"; else pass "no hostname committed in cloudflared.yml"; fi
  route() { cfd ingress rule "https://example.com$1" | sed -n 's/^[[:space:]]*service:[[:space:]]*//p' | head -n1; }
  WH=/webhooks/source/github/events/manual
  svc="$(route "$WH")"
  if [ -n "$svc" ] && [[ "$svc" != http_status:* ]] && [[ "$svc" == http://* ]]; then pass "webhook path routes to Coolify ($svc)"; else fail "webhook path routes to Coolify" "service='$svc'"; fi
  for p in / /login /api/v1/deploy /api/v1/servers /webhooks/source/gitlab/events /webhooks \
           /webhooks/source/github/events /webhooks/source/github/events/ \
           "$WH/" "${WH}x" "$WH/x" "$WH.json" "/x$WH" "/api$WH" "//webhooks/source/github/events/manual" \
           "/webhooks//source/github/events/manual" "/Webhooks/source/github/events/manual" \
           "/webhooks/source/github/events/Manual" "/WEBHOOKS/SOURCE/GITHUB/EVENTS/MANUAL" \
           "/webhooks/source/github/events/manual%2f" "/webhooks/source/github/events/manual/../../login"; do
    svc="$(route "$p")"
    if [ "$svc" = "http_status:404" ]; then pass "404 for $p"; else fail "404 for $p" "service='$svc'"; fi
  done
fi

echo
if [ "$FAILS" -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "$FAILS CHECK(S) FAILED"; exit 1; fi
