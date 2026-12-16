#!/usr/bin/env bash
# Offline checks for the Ansible baseline: no VPS, no Grafana, no Coolify, no terraform.
# Expectations come from specs/3-ansible-agent-baseline (FR-001, 007, 009, 010, 012,
# contracts/telemetry-labels.md, data-model.md). Never reads or writes ansible/secrets.yml.
# ANSIBLE_DIR can point at a modified copy of ansible/ (used to prove the tests fail on faults).
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADIR="$(cd "${ANSIBLE_DIR:-$HERE/..}" && pwd)"
REPO_ANSIBLE="$(cd "$HERE/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Tools from the project venv when present (uv sync), otherwise from PATH.
[[ -d "$REPO_ANSIBLE/.venv/bin" ]] && PATH="$REPO_ANSIBLE/.venv/bin:$PATH"
PY=python3
[[ -x "$REPO_ANSIBLE/.venv/bin/python" ]] && PY="$REPO_ANSIBLE/.venv/bin/python"
export ANSIBLE_FORCE_COLOR=0 ANSIBLE_NOCOLOR=1 ANSIBLE_LOCALHOST_WARNING=False \
  ANSIBLE_INVENTORY_UNPARSED_WARNING=False PYTHONWARNINGS=ignore

FAILS=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1${2:+: $2}"; FAILS=$((FAILS + 1)); }
skip() { echo "SKIP $1${2:+: $2}"; }
# check NAME: pass when the previous command succeeded (status in $?), else fail with $2.
last() { tail -n 3 "$1" 2>/dev/null | tr '\n' ' '; }

# Work copy with dummy secrets: the operator's secrets.yml is neither read nor copied.
W="$TMP/ansible"
mkdir -p "$W"
(cd "$ADIR" && tar --exclude=./.venv --exclude=./.ansible --exclude=./secrets.yml -cf - .) | tar -xf - -C "$W"
DUMMY_TOKEN="glc_$(printf 'Z%.0s' {1..32})"
cat >"$W/secrets.yml" <<YML
coolify_api_token: "1|$(printf 'q%.0s' {1..40})"
grafana_cloud_token: "$DUMMY_TOKEN"
YML
# The installation's settings (ops-stack.yml next to the work copy), example values only.
cp "$HERE/ops-stack.test.yml" "$TMP/ops-stack.yml"
echo "{}" >"$TMP/extra.yml"
export APPS_JSON='{"alpha":{"ip":"192.0.2.10"},"beta":{"ip":"192.0.2.11"}}'
export BACKUPS_JSON='{"alpha":{"bucket":"b-alpha","key_id":"id-alpha","key":"key-alpha"},"beta":{"bucket":"b-beta","key_id":"id-beta","key":"key-beta"}}'
cd "$W" || exit 1

# ---- 1. lint and syntax ----
if ansible-lint >"$TMP/lint.out" 2>&1; then pass "ansible-lint"; else fail "ansible-lint" "$(last "$TMP/lint.out")"; fi
if ansible-playbook -i inventory.sh -e "@$TMP/extra.yml" --syntax-check baseline.yml >"$TMP/syn.out" 2>&1; then
  pass "ansible-playbook --syntax-check"; else fail "ansible-playbook --syntax-check" "$(last "$TMP/syn.out")"; fi

# ---- 2. inventory ----
inv="$(./inventory.sh --list 2>"$TMP/inv.err")" || inv=""
if jq -e '(.all.hosts | sort) == ["alpha","beta"]
    and ._meta.hostvars.alpha.ansible_host == "192.0.2.10"
    and ._meta.hostvars.beta.ansible_host == "192.0.2.11"' <<<"$inv" >/dev/null 2>&1; then
  pass "inventory: two apps become two hosts with ansible_host"; else
  fail "inventory: two apps become two hosts with ansible_host" "$(last "$TMP/inv.err")"; fi

ansible all -i inventory.sh -c local -m ansible.builtin.debug -a var=app_name >"$TMP/appname.out" 2>&1
if grep -q '"app_name": "alpha"' "$TMP/appname.out" && grep -q '"app_name": "beta"' "$TMP/appname.out"; then
  pass "inventory: app_name equals the app name"; else fail "inventory: app_name equals the app name" "$(last "$TMP/appname.out")"; fi

if APPS_JSON='{}' ./inventory.sh --list >/dev/null 2>"$TMP/empty.err"; then
  fail "inventory: empty apps must fail" "exit 0"; else pass "inventory: empty apps fails"; fi

# Any connection attempt would be refused at once (ProxyCommand=false) and show as UNREACHABLE.
ansible-playbook -i inventory.sh -e "@$TMP/extra.yml" --limit nosuch \
  -e 'ansible_ssh_common_args="-o ProxyCommand=false"' baseline.yml >"$TMP/limit.out" 2>&1
rc=$?
if [[ $rc -ne 0 ]] && ! grep -qiE 'UNREACHABLE|TASK \[' "$TMP/limit.out" && grep -qi 'no hosts' "$TMP/limit.out"; then
  pass "inventory: unknown --limit fails without contacting a host"; else
  fail "inventory: unknown --limit fails without contacting a host" "rc=$rc $(last "$TMP/limit.out")"; fi

# ---- 3. preflight stops before any role (check mode, local connection: changes nothing) ----
for secret in coolify_api_token grafana_cloud_token; do
  cp "$W/secrets.yml" "$TMP/secrets.good"
  sed -i "s|^$secret:.*|$secret: \"\"|" "$W/secrets.yml"
  ansible-playbook -i 'alpha,' -c local --check -e "@$TMP/extra.yml" baseline.yml >"$TMP/pre.out" 2>&1
  rc=$?
  cp "$TMP/secrets.good" "$W/secrets.yml"
  if [[ $rc -ne 0 ]] && grep -q "$secret is missing or empty" "$TMP/pre.out" \
    && ! grep -qE 'TASK \[(docker|alloy|coolify_server) :' "$TMP/pre.out" \
    && ! grep -qE 'TASK \[Preflight \| (remote|query|Coolify|find|key)' "$TMP/pre.out"; then
    pass "preflight: empty $secret fails before any other task"; else
    fail "preflight: empty $secret fails before any other task" "rc=$rc $(last "$TMP/pre.out")"; fi
done

# The dummy secrets are plain text, so a run that has every value must stop right there.
ansible-playbook -i 'alpha,' -c local --check -e "@$TMP/extra.yml" baseline.yml >"$TMP/plain.out" 2>&1
rc=$?
if [[ $rc -ne 0 ]] && grep -q "secrets.yml is not encrypted" "$TMP/plain.out" \
  && ! grep -qE 'TASK \[(docker|alloy|coolify_server) :' "$TMP/plain.out"; then
  pass "preflight: plain-text secrets.yml is refused"; else
  fail "preflight: plain-text secrets.yml is refused" "rc=$rc $(last "$TMP/plain.out")"; fi

# With an encrypted file the same run gets past that check (and stops later: not Ubuntu 24.04).
echo dummy >"$TMP/vault.pass"
cp "$W/secrets.yml" "$TMP/secrets.good"
ansible-vault encrypt --vault-password-file "$TMP/vault.pass" "$W/secrets.yml" >/dev/null 2>&1
ansible-playbook -i 'alpha,' -c local --check --vault-password-file "$TMP/vault.pass" -e "@$TMP/extra.yml" \
  baseline.yml >"$TMP/vault.out" 2>&1
cp "$TMP/secrets.good" "$W/secrets.yml"
if grep -q 'expected Ubuntu 24.04' "$TMP/vault.out"; then
  pass "preflight: encrypted secrets.yml is accepted, other systems are refused"; else
  fail "preflight: encrypted secrets.yml is accepted, other systems are refused" "$(last "$TMP/vault.out")"; fi

# ---- 4. rendered config.alloy ----
render() { # app, output
  ansible "$1" -i inventory.sh -c local -m ansible.builtin.template \
    -e "@secrets.yml" -e "@$TMP/extra.yml" -e "@$TMP/ops-stack.yml" -e "@roles/alloy/defaults/main.yml" \
    -a "src=$W/roles/alloy/templates/config.alloy.j2 dest=$2" >"$TMP/render.out" 2>&1
}
if render alpha "$TMP/alpha.alloy" && render beta "$TMP/beta.alloy"; then
  a="$TMP/alpha.alloy"; why=""
  grep -Pzoq 'target_label\s*=\s*"app"\s*\n\s*replacement\s*=\s*"alpha"' "$a" || why+="metrics app label missing; "
  grep -Pzoq 'target_label\s*=\s*"job"\s*\n\s*replacement\s*=\s*"node"' "$a" || why+="job node missing; "
  grep -Eq 'labels\s*=\s*\{app = "alpha", job = "vps"\}' "$a" || why+="log labels app/job=vps missing; "
  grep -q beta "$a" && why+="other app name leaked; "
  grep -q alpha "$TMP/beta.alloy" && why+="alpha leaked into beta; "
  grep -qF "$DUMMY_TOKEN" "$a" && why+="token literal in config; "
  grep -qE '0\.0\.0\.0|\[::\]|listen' "$a" && why+="config opens a listener; "
  grep -q 'custom_queries_config_path = "/etc/alloy/pgboss-queries.yaml"' "$a" || why+="pg-boss custom queries not wired; "
  grep -q 'FROM monitoring.pgboss_stats()' "$W/roles/alloy/files/pgboss-queries.yaml" || why+="pg-boss query does not use pgboss_stats(); "
  [[ -z "$why" ]] && pass "config.alloy: app/job/vps labels, pg-boss queries, no token literal, no listener" || fail "config.alloy" "$why"
else
  fail "config.alloy renders" "$(last "$TMP/render.out")"
fi
# HTTP server argument: every listen-addr in the repo must be loopback (FR-010).
addrs="$(grep -rhoE 'listen-addr=[^ "'"'"']*' "$W/roles" "$W/baseline.yml" "$W/group_vars" 2>/dev/null || true)"
if [[ -n "$addrs" ]] && ! grep -vE 'listen-addr=(127\.0\.0\.1|localhost|\[::1\]):' <<<"$addrs" >/dev/null; then
  pass "alloy HTTP server argument is loopback only"; else
  fail "alloy HTTP server argument is loopback only" "found: ${addrs:-none}"; fi
if command -v alloy >/dev/null 2>&1; then
  if alloy validate "$TMP/alpha.alloy" >"$TMP/validate.out" 2>&1; then
    pass "alloy validate ($(alloy --version | head -1))"; else fail "alloy validate" "$(last "$TMP/validate.out")"; fi
else
  skip "alloy validate" "no alloy binary on PATH"
fi

# ---- 4a. proxy compose and the deploy placeholder (specs/11-app-services/contracts/placeholder.md) ----
render_cs() { # template, output
  ansible alpha -i inventory.sh -c local -m ansible.builtin.template \
    -e "@$TMP/ops-stack.yml" -e "@roles/coolify_server/defaults/main.yml" -e "@group_vars/all.yml" \
    -a "src=$W/roles/coolify_server/templates/$1 dest=$2" >"$TMP/render-cs.out" 2>&1
}
if render_cs proxy-compose.yml.j2 "$TMP/proxy.yml" && render_cs placeholder-dynamic.yaml.j2 "$TMP/placeholder.yaml"; then
  why=""
  "$PY" - "$TMP/proxy.yml" "$TMP/placeholder.yaml" "$W/roles/coolify_server/files/placeholder/Caddyfile" \
    >"$TMP/placeholder.out" 2>&1 <<'PY' || why+="$(tail -n 1 "$TMP/placeholder.out"); "
import re, sys, yaml
proxy = yaml.safe_load(open(sys.argv[1]))
dyn = yaml.safe_load(open(sys.argv[2]))
caddy = open(sys.argv[3]).read()
p = proxy["services"]["placeholder"]
assert p["container_name"] == "ops-stack-placeholder", "placeholder container name"
assert re.search(r"@sha256:[0-9a-f]{64}$", p["image"]), "placeholder image not pinned by digest"
assert "ports" not in p, "placeholder publishes ports"
assert p["user"] != "0" and not p["user"].startswith("0:"), "placeholder runs as root"
assert p.get("read_only") is True and "ALL" in p.get("cap_drop", []), "placeholder not locked down"
assert p["networks"] == ["coolify"], "placeholder not on the coolify network only"
assert all(v.endswith(":ro") for v in p["volumes"]), "placeholder volume writable"
routers = dyn["http"]["routers"]
assert {r["entryPoints"][0] for r in routers.values()} == {"http", "https"}, "placeholder entrypoints"
assert all(r["priority"] == 1 for r in routers.values()), "placeholder priority is not 1"
assert all(r["rule"] == "HostRegexp(`.+`)" for r in routers.values()), "placeholder rule"
url = dyn["http"]["services"]["ops-stack-placeholder"]["loadBalancer"]["servers"][0]["url"]
assert url == "http://ops-stack-placeholder:8080", "placeholder service url"
assert "status 503" in caddy and 'Retry-After "15"' in caddy and 'Cache-Control "no-store"' in caddy, "placeholder response"
assert re.search(r"^\s*method GET", caddy, re.M), "placeholder answers only GET"
PY
  grep -qE 'https?://' "$W/roles/coolify_server/files/placeholder/index.html" && why+="placeholder page loads external resources; "
  [[ -z "$why" ]] && pass "placeholder: pinned, unprivileged, priority 1 on http and https, 503 page" || fail "placeholder" "$why"
else
  fail "proxy compose and placeholder render" "$(last "$TMP/render-cs.out")"
fi

# ---- 4b. backup scripts and the encryption key (tests/app-backup.sh needs root and Docker, so it is not run here) ----
B="$W/roles/backup/files"; why=""
for f in app-backup walg archive-wal init-app-role.sh; do bash -n "$B/$f" 2>/dev/null || why+="$f syntax; "; done
bash -n "$HERE/app-backup.sh" || why+="tests/app-backup.sh syntax; "
grep -q 'BEGIN PGP PUBLIC KEY BLOCK' "$B/backup-public.asc" || why+="no public key; "
grep -q 'PRIVATE' "$B/backup-public.asc" && why+="PRIVATE KEY in the repo; "
# The whole capability list, however it is wrapped over lines.
tr '\n' ' ' <"$ADIR/../terraform/modules/app-backup/main.tf" | grep -qE 'capabilities *= *\[[^]]*(delete|writeBuckets|writeBucketRetentions|bypassGovernance)' && why+="the VPS key may delete or change the bucket; "
[[ -z "$why" ]] && pass "backup: scripts parse, public key only, VPS key cannot delete" || fail "backup" "$why"

# ---- 5. dashboard ----
DASH="$ADIR/../grafana/app-dashboard.json"
if [[ ${DASHBOARD:-} ]]; then DASH="$DASHBOARD"; fi
"$PY" -I - "$DASH" <<'PY' >"$TMP/dash.out" 2>&1 && pass "dashboard: queries use app/job labels from the contract" || fail "dashboard" "$(tr '\n' ' ' <"$TMP/dash.out")"
import json, re, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception as e:
    sys.exit(f"not valid JSON: {e}")
bad = []
def walk(o):
    if isinstance(o, dict):
        ds = o.get("datasource")
        if "expr" in o and isinstance(ds, dict):
            kind = ds.get("type")
            expr = o["expr"]
            if 'app="$app"' not in expr:
                bad.append(f'{kind} query without app="$app": {expr}')
            if kind == "loki" and 'job="vps"' not in expr:
                bad.append(f'loki query without job="vps": {expr}')
            allowed = {"app", "job", "instance", "source", "level"}
            if kind == "prometheus":
                allowed |= {"mode", "mountpoint", "code", "queue", "state"}
                scope = expr
            else:
                # Labels are only in the stream selector; filters after it work on entry metadata or parsed fields.
                scope = " ".join(re.findall(r'(?<![{])\{([^{}]*)\}(?![}])', expr))
            for m in re.finditer(r'([A-Za-z_][A-Za-z0-9_]*)\s*(=~|!~|!=|=)\s*"', scope):
                if m.group(1) not in allowed:
                    bad.append(f"label {m.group(1)} outside the contract: {expr}")
            if kind not in ("prometheus", "loki"):
                bad.append(f"unexpected datasource type {kind}")
            n.append(expr)
        elif "expr" in o and "datasource" not in o:
            bad.append(f"query without datasource: {o['expr']}")
        for v in o.values():
            walk(v)
    elif isinstance(o, list):
        for v in o:
            walk(v)
n = []
walk(d)
if not n:
    bad.append("no queries found")
if bad:
    sys.exit("; ".join(bad[:3]))
PY

# ---- 6. secrets and pins ----
G="$TMP/gitcheck"
mkdir "$G" && git -C "$G" init -q && cp "$ADIR/.gitignore" "$G/" 2>/dev/null
why=""
for f in secrets.yml .secrets.yml.swp secrets.yml.bak secrets.yml~; do
  git -C "$G" check-ignore -q "$f" || why+="$f not ignored; "
done
git -C "$G" check-ignore -q secrets.example.yml && why+="secrets.example.yml ignored; "
[[ -n "$(git -C "$ADIR" ls-files secrets.yml 2>/dev/null)" ]] && why+="secrets.yml is tracked; "
[[ -z "$why" ]] && pass "secrets.yml and editor copies are gitignored" || fail "gitignore" "$why"

if git -C "$ADIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 && [[ -n "$(git -C "$ADIR" ls-files . | head -1)" ]]; then
  files="$(git -C "$ADIR" ls-files -z . | xargs -0 -I{} echo "$ADIR/{}")"
else
  files="$(cd "$ADIR" && find . -type f -not -path './.venv/*' -not -path './.ansible/*' -not -name secrets.yml | sed "s|^\.|$ADIR|")"
fi
hits="$(while IFS= read -r f; do [[ -f "$f" ]] && grep -HEn 'glc_[A-Za-z0-9_+/=-]{20,}|[0-9]+\|[A-Za-z0-9]{40,}' "$f" | cut -d: -f1,2; done <<<"$files" | sed "s|$ADIR/||")"
if [[ -z "$hits" ]]; then pass "no plausible token in ansible/ files"; else fail "token-like string" "$(tr '\n' ' ' <<<"$hits")"; fi

"$PY" -I - "$ADIR" <<'PY' >"$TMP/pins.out" 2>&1 && pass "secrets.example.yml empty, group_vars versions pinned" || fail "secrets/pins" "$(tr '\n' ' ' <"$TMP/pins.out")"
import re, sys, yaml
a = sys.argv[1]
bad = []
ex = yaml.safe_load(open(f"{a}/secrets.example.yml")) or {}
for k, v in ex.items():
    if v not in ("", None):
        bad.append(f"secrets.example.yml {k} is not empty")
gv = yaml.safe_load(open(f"{a}/group_vars/all.yml")) or {}
vers = {k: v for k, v in gv.items() if k.endswith("_version")}
if not vers:
    bad.append("no *_version pins in group_vars/all.yml")
for k, v in vers.items():
    s = str(v).strip()
    if not s or s.lower() in ("latest", "present") or re.search(r"[*?<>^]", s):
        bad.append(f"{k}={s!r} is not an exact pin")
if bad:
    sys.exit("; ".join(bad))
PY

# ---- 7. new-app.yml (own fakes for Coolify, Cloudflare and gh; see tests/new-app.sh) ----
if [[ -x "$HERE/new-app.sh" ]]; then
  ANSIBLE_DIR="$ADIR" "$HERE/new-app.sh" >"$TMP/new-app.out" 2>&1
  na_rc=$?
  grep -E '^(PASS|FAIL|SKIP)' "$TMP/new-app.out"
  na_fail=$(grep -c '^FAIL' "$TMP/new-app.out")
  [[ $na_rc -ne 0 && $na_fail -eq 0 ]] && { fail "new-app.sh" "exit $na_rc: $(last "$TMP/new-app.out")"; na_fail=0; }
  FAILS=$((FAILS + na_fail))
fi

echo
if [[ $FAILS -eq 0 ]]; then echo "ALL OFFLINE CHECKS PASSED"; else echo "$FAILS CHECK(S) FAILED"; exit 1; fi
