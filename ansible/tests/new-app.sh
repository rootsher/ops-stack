#!/usr/bin/env bash
# Offline tests for ansible/new-app.yml (the new-app command), run by offline.sh or alone.
# Expectations come from specs/9-app-template (spec.md US2, edge cases, FR-007..FR-012;
# data-model.md; contracts/app-contract.md) and specs/4-postgres-backups (FR-014, FR-017, US5,
# contracts/database-setup.md), not from how roles/new_app is written.
# Black box: ansible-playbook -> fake `gh` (tests/fakes/bin/gh) + one loopback fake server for
# Coolify 4.7, Cloudflare and the app address (tests/fakes/server.py), and a fake `ssh`
# (tests/fakes/bin/ssh) that runs remote commands here with a scenario directory as the VPS's
# /opt/app-backup/mount. Every scenario has its own
# server on a free port, scenarios run in parallel. No real service, no ansible/secrets.yml.
# ANSIBLE_DIR can point at a modified copy of ansible/ (to prove the tests fail on faults).
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADIR="$(cd "${ANSIBLE_DIR:-$HERE/..}" && pwd)"
REPO_ANSIBLE="$(cd "$HERE/.." && pwd)"
FAKES="$HERE/fakes"
TMP="$(mktemp -d)"
RES="$TMP/res"; OUT="$TMP/out"; mkdir -p "$RES" "$OUT"
SHM_BEFORE="$(ls /dev/shm 2>/dev/null | sort)"
cleanup() { pkill -P $$ 2>/dev/null; for f in "$TMP"/*.pid; do [[ -f $f ]] && kill "$(cat "$f")" 2>/dev/null; done; [[ -n ${KEEP:-} ]] && echo "kept $TMP" >&2 || rm -rf "$TMP"; }
trap cleanup EXIT

[[ -d "$REPO_ANSIBLE/.venv/bin" ]] && PATH="$REPO_ANSIBLE/.venv/bin:$PATH"
export ANSIBLE_FORCE_COLOR=0 ANSIBLE_NOCOLOR=1 ANSIBLE_LOCALHOST_WARNING=False \
  ANSIBLE_INVENTORY_UNPARSED_WARNING=False PYTHONWARNINGS=ignore ANSIBLE_DEPRECATION_WARNINGS=False
export TMPDIR="$TMP"

rand() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c "$1"; }
CTOK="1|dummycoolify$(rand 40)"; FTOK="dummycloudflare$(rand 40)"; VPW="dummyvault$(rand 30)"
VPF="$TMP/vault.pass"; echo "$VPW" >"$VPF"
BSENT="dummyb2key$(rand 30)" # in walg.env on the fake VPS; the command must never read it
APPS_DEFAULT='{"alpha":{"ip":"192.0.2.10"},"beta":{"ip":"192.0.2.11"}}'
FAST=(-e new_app_db_retries=5 -e new_app_db_delay=1 -e new_app_deploy_retries=10 -e new_app_deploy_delay=1
  -e new_app_ready_retries=3 -e new_app_ready_delay=1)

# Work copy of ansible/ with dummy, vault-encrypted secrets (the operator's file is never read).
W="$TMP/ansible"; mkdir -p "$W"
cp "$HERE/ops-stack.test.yml" "$TMP/ops-stack.yml"
(cd "$ADIR" && tar --exclude=./.venv --exclude=./.ansible --exclude=./secrets.yml --exclude=./tests -cf - .) | tar -xf - -C "$W"
mksecrets() { # DIR, yaml text, plain|vault
  printf '%s\n' "$2" >"$1/secrets.yml"
  [[ ${3:-vault} == vault ]] && ansible-vault encrypt --vault-password-file "$VPF" "$1/secrets.yml" >/dev/null 2>&1
}
SEC_OK="coolify_api_token: \"$CTOK\"
cloudflare_api_token: \"$FTOK\""
mksecrets "$W" "$SEC_OK"
grep -q '^\$ANSIBLE_VAULT;' "$W/secrets.yml" || { echo "FAIL setup: could not encrypt the dummy secrets"; exit 1; }
variant() { # NAME, yaml, [plain]: private copy of the work tree with other secrets
  local d="$TMP/w-$1"; cp -a "$W" "$d"; mksecrets "$d" "$2" "${3:-vault}"; WD="$d"
}

# ---------------------------------------------------------------- scenario plumbing
pass() { echo "PASS $1" >>"$RESF"; }
fail() { echo "FAIL $1${2:+: $2}" >>"$RESF"; }
lastl() { tail -n 4 "$1" 2>/dev/null | tr '\n' ' ' | cut -c1-300; }
api() { curl -s --max-time 10 "$@"; }
dump() { api "http://127.0.0.1:$PORT/__state" >"$ST"; }
J() { jq -r "$1" "$ST"; }
ctl() { api -X POST -d "$1" "http://127.0.0.1:$PORT/__ctl" >/dev/null; }
seed() { api -X POST -d "$1" "http://127.0.0.1:$PORT/__seed" >/dev/null; }
seedmod() { dump; seed "$(jq -c "$1" "$ST")"; } # jq filter on the state, producing the keys to replace
writes() { dump; J '.writes'; }
srv_start() {
  $PY "$FAKES/server.py" "$TMP/$SC.port" "$CTOK" "$FTOK" "$TMP" &
  echo $! >"$TMP/$SC.pid"
  for _ in $(seq 100); do [[ -f $TMP/$SC.port ]] && break; sleep 0.1; done
  PORT="$(cat "$TMP/$SC.port")"; ST="$TMP/$SC.st"
}
# rp TAG ansible-args...: one run of new-app.yml against this scenario's fakes. Sets RC and OUTF.
rp() {
  local tag=$1; shift; OUTF="$OUT/$SC.$tag"
  (cd "$WD" && env APPS_JSON="$APPS" FAKE_PORT="$PORT" FAKE_SSH_ROOT="$SSHD" PATH="$FAKES/bin:$PATH" \
    ANSIBLE_LOCAL_TEMP="$TMP/at-$SC" ANSIBLE_REMOTE_TEMP="$TMP/ar-$SC" \
    ansible-playbook -i inventory.sh --vault-password-file "$VPF" \
    -e "coolify_api_url=http://127.0.0.1:$PORT/coolify/api/v1" \
    -e "cloudflare_api_url=http://127.0.0.1:$PORT/cf/client/v4" \
    -e "new_app_ready_url=http://127.0.0.1:$PORT/ready" "${FAST[@]}" "$@" new-app.yml) >"$OUTF" 2>&1
  RC=$?
}
ra() { local t=$1; shift; rp "$t" -l "${APP:-alpha}" "$@"; }
vcheck() { dump; "$PY" -I "$FAKES/verify.py" check "$ST" "${APP:-alpha}" "${IP:-192.0.2.10}" "$@"; }
vpass() { # NAME [once]: pass when verify.py finds no problem
  local p; p="$(vcheck "${@:2}" | tr '\n' ';')"; [[ -z $p ]] && pass "$1" || fail "$1" "$p"
}
refused() { # NAME [regex]: the run failed, nothing was written anywhere
  local w; w="$(writes)"
  if [[ $RC -ne 0 && $w -eq 0 ]] && { [[ -z ${2:-} ]] || grep -qiE "$2" "$OUTF"; }; then pass "$1"
  else fail "$1" "rc=$RC writes=$w $(lastl "$OUTF")"; fi
}
ssh_mount() { # [FILE...]: the fake VPS has /opt/app-backup/mount with the baseline files, except the ones named
  rm -rf "$SSHD"; mkdir -p "$SSHD/mount"; : >"$SSHD/calls"
  local f; for f in archive-wal init-app-role.sh walg.env; do
    [[ " $* " == *" $f "* ]] && continue
    printf '#!/bin/sh\n# %s\nAPP_BACKUP_STORE=file:///x\nB2_KEY=%s\n' "$f" "$BSENT" >"$SSHD/mount/$f"; chmod 755 "$SSHD/mount/$f"
  done
}
sshcalls() { wc -l <"$SSHD/calls"; }
nwrites() { dump; J '[.log[]|select(.write)]|length'; }
srvs() { echo "[{\"name\":\"$1\",\"uuid\":\"srv-$1\",\"ip\":\"${2:-192.0.2.10}\",\"reachable\":${3:-true},\"usable\":${4:-true}}]"; }

MAXJ="$(nproc)"; ORDER="$RES/order"; : >"$ORDER"
scen() { # NAME function args...
  local n=$1; shift
  [[ -z ${ONLY:-} || $n =~ $ONLY ]] || return 0 # debugging aid: ONLY='^(happy|repair)$'
  while (($(jobs -rp | wc -l) >= MAXJ)); do wait -n; done
  echo "$n" >>"$ORDER"
  (SC="$n"; RESF="$RES/$n"; : >"$RESF"; WD="$W"; APPS="$APPS_DEFAULT"; APP=alpha; IP=192.0.2.10
   SSHD="$TMP/ssh-$n"; ssh_mount
   srv_start; trap 'kill "$(cat "$TMP/$SC.pid")" 2>/dev/null' EXIT; "$@") &
}
PY=python3

# ---------------------------------------------------------------- scenarios
sc_happy() { # US2.1: new app, all resources once; then the second run; then a second app
  ra first -vvv
  [[ $RC -eq 0 ]] && pass "new app: command succeeds" || fail "new app: command succeeds" "rc=$RC $(lastl "$OUTF")"
  dump; J '[.log[]|select(.write)]|length' >"$TMP/base.n"; cp "$ST" "$TMP/base.state"
  "$PY" -I "$FAKES/verify.py" summary "$ST" alpha >"$TMP/base.summary"
  local a b; a="$(vcheck once | grep -vE 'written|before the|last write|another repository' | tr '\n' ';')"
  b="$(vcheck once | grep -E 'written|before the|last write|another repository' | tr '\n' ';')"
  [[ -z $a ]] && pass "new app: right names and settings (private repo, read-only deploy key, proxied A record, push-only JSON webhook, same secret both sides, DATABASE_URL runtime-only, DB not public)" || fail "new app: names and settings" "$a"
  [[ -z $b ]] && pass "new app: each resource created exactly once; DATABASE_URL and password before DB start; webhook secret in Coolify before the GitHub hook" || fail "new app: once and order" "$b"
  [[ $(sshcalls) -ge 1 ]] && pass "new app: the baseline files were looked for on the VPS over ssh (FR-014)" || fail "new app: no ssh call, the files on the VPS were not checked"
  [[ $(J '.ready_hits') -ge 1 ]] && pass "new app: success only after the app address was asked (FR-008)" || fail "new app: ready address never asked"
  # FR-011: no secret in output at -vvv, none in gh's argv
  local pw hs pk apw leaks=""
  pw="$(J '.dbs[0].postgres_password')"; hs="$(J '.apps[0].manual_webhook_secret_github')"
  pk="$(J '.keys[0].private_key|split("\n")[2]')"; apw="$(J '.dbenvs[.dbs[0].uuid][0].value')"
  for s in "$pw" "$apw" "$hs" "$pk" "$CTOK" "$FTOK" "$VPW" "$BSENT"; do
    [[ ${#s} -ge 20 ]] || { leaks+="(empty probe) "; continue; }
    grep -qF -- "$s" "$OUTF" && leaks+="output has ${s:0:6}...; "
    jq -e --arg s "$s" '[.argv[]|join(" ")|contains($s)]|any' "$ST" >/dev/null && leaks+="gh argv has ${s:0:6}...; "
    grep -qF -- "$s" "$SSHD/calls" && leaks+="ssh argv has ${s:0:6}...; "
  done
  [[ "$pw" != "$apw" && -n $apw ]] && pass "the app role's password (APP_DB_PASSWORD) differs from the superuser password Coolify made (FR-017)" || fail "app role password equals the superuser password or is missing"
  jq -e --arg a "$apw" --arg b "$BSENT" '[.log[]|select(.write)|.body|tojson|contains($b)]|any' "$ST" >/dev/null && leaks+="walg.env content was sent to Coolify or GitHub; "
  [[ -z $leaks ]] && pass "no token, password, webhook secret or private key in -vvv output or gh argv" || fail "secrets leaked" "$leaks"
  [[ $(J '[.argv[]|select(.[0]=="api")]|length') -gt 5 ]] || fail "gh fake was not used"
  # SC-003 / FR-009: second run, and a finished app needs no ssh: the VPS is made unreachable
  local w0 c0; w0="$(nwrites)"; c0="$(sshcalls)"; touch "$SSHD/fail"
  ra second -vvv
  grep -q dummyclonetoken "$OUTF" && fail "second run: GitHub's temporary clone token in the output" || pass "second run: GitHub's temporary clone token is not in -vvv output"
  [[ $(sshcalls) -eq $c0 ]] && pass "second run: a finished app needs no ssh (no call to the VPS)" || fail "second run: ssh was called" "$(tail -n 2 "$SSHD/calls" | cut -c1-120)"
  [[ $RC -eq 0 && $(nwrites) -eq $w0 ]] && pass "second run: success, zero write requests" || fail "second run: zero writes" "rc=$RC $(lastl "$OUTF")"
  grep -qE 'alpha +: ok=[0-9]+ +changed=0 ' "$OUTF" && pass "second run: changed=0" || fail "second run: changed=0" "$(grep -E '^alpha +:' "$OUTF")"
  vpass "second run: state still complete, no duplicates"
  # FR-011: other secrets for every app
  rm -f "$SSHD/fail"; APP=beta; IP=192.0.2.11; ra beta
  local ok=1; [[ $RC -eq 0 ]] || ok=0
  vpass "second app: complete"
  [[ $(J '[.keys[].public_key|split(" ")[1]]|unique|length') -eq 2 && $(J '[.hooks[][].config.secret]|unique|length') -eq 2 \
    && $(J '[.dbs[].postgres_password]|unique|length') -eq 2 && $(J '[.gh_keys[][].key]|unique|length') -eq 2 \
    && $(J '[.dbenvs[][].value]|unique|length') -eq 2 ]] \
    && pass "deploy key, webhook secret, superuser and app role password differ per app (FR-011)" || fail "per-app secrets are not distinct"
}

sc_adopt() { # own DNS record with an old IP is updated; look-alike resources of others are left alone
  seedmod '{records: [{id:"rec-old",type:"A",name:"alpha-app.example.com",content:"198.51.100.9",proxied:false,ttl:1,comment:"managed by ops-stack"},
      {id:"rec-x",type:"A",name:"xalpha-app.example.com",content:"203.0.113.5",proxied:true,comment:"mine"}],
    projects: [{uuid:"p-o",name:"app-alpha2"}], keys: [{uuid:"k-o",name:"app-alpha-deploy-old",public_key:"ssh-ed25519 AAAA x"}],
    apps: [{uuid:"a-o1",name:"other",fqdn:"https://xalpha-app.example.com",git_repository:"git@github.com:example-owner/o.git",git_branch:"main",project_uuid:"p-o",server_uuid:"srv-beta"},
      {uuid:"a-o2",name:"other2",fqdn:"https://alpha-app.example.com.example.com,http://www-alpha-app.example.com",git_repository:"git@github.com:example-owner/o2.git",git_branch:"main",project_uuid:"p-o",server_uuid:"srv-beta"},
      {uuid:"a-o3",name:"app-alpha-extra",fqdn:null,git_repository:"git@github.com:example-owner/x.git",git_branch:"main",project_uuid:"p-o",server_uuid:"srv-alpha"}],
    dbs: [{uuid:"d-o",name:"app-alpha-db2",project_uuid:"p-o",server_uuid:"srv-alpha",status:"running:healthy",started_at:"x"}]}'
  ra adopt
  [[ $RC -eq 0 ]] && pass "adoption: succeeds next to look-alike resources of other apps" || fail "adoption: succeeds" "rc=$RC $(lastl "$OUTF")"
  vpass "adoption: own DNS record with an old IP was updated to the server, proxied; app complete"
  dump
  [[ $(J '[.log[]|select(.svc=="cf" and .write)|.method]|join(",")') == "PATCH" && $(J '.records|length') -eq 2 \
    && $(J '[.projects[],.apps[],.keys[],.dbs[]]|length') -eq 10 ]] \
    && pass "adoption: DNS record patched once (no second record), foreign records and resources untouched" \
    || fail "adoption: side effects" "$(J '[.log[]|select(.svc=="cf" and .write)|.method]|join(",")') records=$(J '.records|length')"
}

sc_resume() { # NAME-step N MODE: the Nth write fails (before or after it took effect), rerun finishes
  local n=$1 mode=$2
  ctl "{\"fail_at\":$n,\"mode\":\"$mode\"}"
  ra a
  local rc1=$RC o1="$OUTF"
  ctl '{"fail_at":0}'
  ra b
  local i=0; while [[ ! -f $TMP/base.summary && $i -lt 600 ]]; do sleep 0.5; i=$((i+1)); done
  dump
  local p s; p="$(vcheck | tr '\n' ';')"
  s="$("$PY" -I "$FAKES/verify.py" summary "$ST" alpha)"
  local label; label="$(jq -r --argjson n "$n" '[.log[]|select(.write)][$n-1]|.svc+" "+.method+" "+(.path|gsub("[0-9a-f]{16}";"ID"))' "$TMP/base.state")"
  local name="resume: write $n ($label) fails, change $([[ $mode == before ]] && echo not applied || echo applied)"
  if [[ $rc1 -ne 0 && $RC -eq 0 && -z $p && "$s" == "$(cat "$TMP/base.summary")" ]]; then pass "$name"
  else fail "$name" "first rc=$rc1 second rc=$RC problems=[$p] same=$([[ $s == "$(cat "$TMP/base.summary")" ]] && echo yes || echo no) $(lastl "$OUTF")"; fi
}

# ---- refusals: rc != 0 and not a single write request anywhere
refuse() { # NAME REGEX setup-fn [run args]   (setup runs inside the scenario)
  local name=$1 rx=$2 setup=$3; shift 3
  $setup
  if [[ ${1:-} == NOL ]]; then rp r; elif (($#)); then rp r "$@"; else ra r; fi
  refused "$name" "$rx"
}
s_nolimit() { :; }
s_nolimit_one() { APPS='{"alpha":{"ip":"192.0.2.10"}}'; }
s_noserver() { seed '{"servers":[]}'; }
s_twoservers() { seedmod '{servers: (.servers + [.servers[0]])}'; }
s_ipmismatch() { seed "{\"servers\":$(srvs alpha 192.0.2.99)}"; }
s_unreachable() { seed "{\"servers\":$(srvs alpha 192.0.2.10 false true)}"; }
s_unusable() { seed "{\"servers\":$(srvs alpha 192.0.2.10 true false)}"; }
s_repo() { seedmod "{repos: (.repos + {\"example-owner/app-alpha\": $1})}"; }
s_repo_plain() { s_repo '{"full_name":"example-owner/app-alpha","private":true,"default_branch":"main"}'; }
s_repo_other() { s_repo '{"full_name":"example-owner/app-alpha","private":true,"default_branch":"main","template_repository":{"full_name":"someone/else"}}'; }
s_repo_public() { s_repo '{"full_name":"example-owner/app-alpha","private":false,"default_branch":"main","template_repository":{"full_name":"example-owner/app-template"}}'; }
s_app_otherdomain() { seed '{"projects":[{"uuid":"p-1","name":"app-alpha"}],"apps":[{"uuid":"a-1","name":"app-alpha","fqdn":"https://example.com","project_uuid":"p-1","server_uuid":"srv-alpha","git_repository":"git@github.com:example-owner/app-alpha.git","git_branch":"main"}]}'; }
s_nottemplate() { ctl '{"gh_template":false}'; }
s_tplinvisible() { ctl '{"gh_template_visible":false}'; }
s_dns() { seedmod "{records: [$1]}"; }
s_dns_foreign() { s_dns '{"id":"r1","type":"A","name":"alpha-app.example.com","content":"198.51.100.9","proxied":true}'; }
s_dns_comment() { s_dns '{"id":"r1","type":"A","name":"alpha-app.example.com","content":"198.51.100.9","proxied":true,"comment":"someone else"}'; }
s_dns_cname() { s_dns '{"id":"r1","type":"CNAME","name":"alpha-app.example.com","content":"example.com","proxied":true,"comment":"managed by ops-stack"}'; }
s_dns_cname2() { s_dns '{"id":"r1","type":"CNAME","name":"alpha-app.example.com","content":"example.com","proxied":true}'; }
s_dns_two() { s_dns '{"id":"r1","type":"A","name":"alpha-app.example.com","content":"192.0.2.10","proxied":true,"comment":"managed by ops-stack"},{"id":"r2","type":"A","name":"alpha-app.example.com","content":"198.51.100.9","proxied":true}'; }
s_nozone() { ctl '{"zone":false}'; }
s_domain_used() { seedmod "{apps: [{uuid:\"a-o\",name:\"other\",fqdn:\"$1\",git_repository:\"git@github.com:example-owner/o.git\",git_branch:\"main\",project_uuid:\"p-o\",server_uuid:\"srv-beta\"}]}"; }
s_domain_used1() { s_domain_used 'https://alpha-app.example.com'; }
s_domain_used2() { s_domain_used 'https://other.example.com,http://alpha-app.example.com'; }
s_dup_projects() { seed '{"projects":[{"uuid":"p-1","name":"app-alpha"},{"uuid":"p-2","name":"app-alpha"}]}'; }
s_dup_keys() { seed '{"keys":[{"uuid":"k-1","name":"app-alpha-deploy","public_key":"ssh-ed25519 AAAA a"},{"uuid":"k-2","name":"app-alpha-deploy","public_key":"ssh-ed25519 AAAB a"}]}'; }
s_dup_apps() { seed '{"projects":[{"uuid":"p-1","name":"app-alpha"}],"apps":[{"uuid":"a-1","name":"app-alpha","project_uuid":"p-1","server_uuid":"srv-alpha","git_repository":"git@github.com:example-owner/app-alpha.git","git_branch":"main"},{"uuid":"a-2","name":"app-alpha","project_uuid":"p-1","server_uuid":"srv-alpha","git_repository":"git@github.com:example-owner/app-alpha.git","git_branch":"main"}]}'; }
s_dup_dbs() { seed '{"projects":[{"uuid":"p-1","name":"app-alpha"}],"dbs":[{"uuid":"d-1","name":"app-alpha-db","project_uuid":"p-1","server_uuid":"srv-alpha"},{"uuid":"d-2","name":"app-alpha-db","project_uuid":"p-1","server_uuid":"srv-alpha"}]}'; }
s_app_wrongrepo() { seed '{"projects":[{"uuid":"p-1","name":"app-alpha"}],"apps":[{"uuid":"a-1","name":"app-alpha","project_uuid":"p-1","server_uuid":"srv-alpha","git_repository":"git@github.com:someone/else.git","git_branch":"main"}]}'; }
s_db_elsewhere() { seed '{"projects":[{"uuid":"p-1","name":"app-alpha"},{"uuid":"p-2","name":"other"}],"dbs":[{"uuid":"d-1","name":"app-alpha-db","project_uuid":"p-2","server_uuid":"srv-beta"}]}'; }
s_cf_reject() { ctl '{"cf_reject":1}'; }
s_coolify_reject() { ctl '{"coolify_reject":1}'; }
s_gh_out() { ctl '{"gh_auth":false}'; }
s_badname() { APPS="{\"$1\":{\"ip\":\"192.0.2.10\"}}"; seed "{\"servers\":$(srvs "$1")}"; APP="$1"; }
sc_refuse_secrets() { # NAME REGEX yaml [plain]
  variant "$SC" "$3" "${4:-vault}"; ra r; refused "$1" "$2"
}
sc_refuse_badname() { s_badname "$1"; ra r; refused "refuse: bad app name '${1:0:12}$([[ ${#1} -gt 12 ]] && echo ...)' (even with a server of that name)"; }

sc_damaged() { # a finished app, then pieces go wrong
  ra full
  [[ $RC -eq 0 ]] || { fail "damaged: first run" "$(lastl "$OUTF")"; return; }
  dump; cp "$ST" "$TMP/$SC.full"
  local auuid; auuid="$(J '.apps[0].uuid')"
  # DATABASE_URL is lost while the DB has already run: refuse, never touch the password
  seedmod "{envs: {\"$auuid\": []}}"
  local w0; w0="$(nwrites)"
  ra lost
  [[ $RC -ne 0 && $(nwrites) -eq $w0 ]] && pass "DATABASE_URL missing and DB already started: refuses with zero writes (no password change)" \
    || fail "DATABASE_URL missing, DB started" "rc=$RC writes=$(( $(nwrites) - w0 )) $(lastl "$OUTF")"
  jq -c '{envs: .envs}' "$TMP/$SC.full" >"$TMP/$SC.envs"; seed "$(cat "$TMP/$SC.envs")"
  # a deployment already in progress (or queued) is waited for, not duplicated
  local st
  for st in in_progress queued; do
    seed "{\"deps\":[{\"deployment_uuid\":\"dep-$st\",\"application_uuid\":\"$auuid\",\"status\":\"$st\",\"polls\":0}]}"
    w0="$(nwrites)"; ra "dep-$st"
    [[ $RC -eq 0 && $(nwrites) -eq $w0 && $(J '.deps|length') -eq 1 && $(J '.deps[0].status') == finished ]] \
      && pass "deployment already $st: waited for, no second deploy" \
      || fail "deployment already $st" "rc=$RC new writes=$(( $(nwrites) - w0 )) deps=$(J '.deps|length') $(lastl "$OUTF")"
  done
}

sc_recreated() { # the operator deletes resources in the panel, then runs the command again
  ra full
  [[ $RC -eq 0 ]] || { fail "recreated: first run" "$(lastl "$OUTF")"; return; }
  # the application is gone, the database runs, started_at is null (as after a start by other means)
  seedmod '{apps: [], envs: {}, dbs: [.dbs[0] | .started_at=null]}'
  local pw apw; pw="$(J '.dbs[0].postgres_password')"; apw="$(J '.dbenvs[.dbs[0].uuid][0].value')"
  ra app
  dump
  [[ $RC -ne 0 && "$(J '.dbs[0].postgres_password')" == "$pw" && "$(J '.dbenvs[.dbs[0].uuid][0].value')" == "$apw" ]] && grep -q 'DATABASE_URL is missing' "$OUTF" \
    && pass "application deleted, database running: refuses, passwords unchanged" || fail "application deleted, database running" "rc=$RC $(lastl "$OUTF")"
  [[ $(J '.hooks["example-owner/app-alpha"][0].active') == false ]] && pass "application deleted: the old hook is inactive until its secret is renewed" || fail "application deleted: old hook still active"
  # the operator restores DATABASE_URL by hand, as the message says
  seedmod "{envs: {(.apps[0].uuid): [{uuid:\"e1\",key:\"DATABASE_URL\",value:(\"postgres://app:$apw@\" + .dbs[0].uuid + \":5432/app\"),is_runtime:true,is_buildtime:false}]}, dbs: [.dbs[0] | .started_at=\"x\"]}"
  ra fixed
  [[ $RC -eq 0 ]] && vpass "application deleted: after restoring DATABASE_URL the app is complete and the webhook secret matches" || fail "application deleted: rerun" "$(lastl "$OUTF")"
  # the database is gone, DATABASE_URL is still there
  seedmod '{dbs: []}'
  local w0; w0="$(nwrites)"
  ra nodb
  [[ $RC -ne 0 && $(nwrites) -eq $w0 ]] && grep -q 'has DATABASE_URL' "$OUTF" && pass "database deleted, DATABASE_URL left: refuses with zero writes" || fail "database deleted" "rc=$RC $(lastl "$OUTF")"
}

sc_repair() { # webhook and repository deploy key damaged on GitHub
  ra full
  [[ $RC -eq 0 ]] || { fail "repair: first run" "$(lastl "$OUTF")"; return; }
  dump
  local repo=example-owner/app-alpha
  seedmod "{hooks: {\"$repo\": [(.hooks[\"$repo\"][0] | .active=false | .events=[\"push\",\"issues\"]),
      {id:555,name:\"web\",active:true,events:[\"push\"],config:{url:\"https://ci.example.com/hook\",content_type:\"json\"}}]},
    gh_keys: {\"$repo\": []}}"
  ra fix
  [[ $RC -eq 0 ]] && pass "repair: broken hook and missing GitHub deploy key: command succeeds" || fail "repair: succeeds" "$(lastl "$OUTF")"
  dump
  [[ $(J "[.hooks[\"$repo\"][]|select(.config.url|test(\"hooks.example.com\"))]|length") -eq 1 \
    && $(J "[.hooks[\"$repo\"][]|select(.id==555)]|length") -eq 1 && $(J "[.log[]|select(.write and .method==\"POST\" and (.path|endswith(\"/hooks\")))]|length") -eq 1 ]] \
    && pass "repair: hook repaired in place (no duplicate), foreign hook untouched" || fail "repair: hook" "$(J ".hooks[\"$repo\"]|length") hooks"
  vpass "repair: hook active push-only with the same secret as Coolify, deploy key re-added read-only from Coolify's key"
}

# ---- database setup (specs/4-postgres-backups, contracts/database-setup.md)
sc_vps() { # NAME FILE...: these baseline files are missing on the VPS (none left: no directory at all): refused before any write
  local name=$1; shift
  [[ ${1:-} == NODIR ]] && { ssh_mount; rm -rf "$SSHD/mount"; } || ssh_mount "$@"
  ra r
  refused "$name" 'baseline\.yml -l alpha'
  [[ $(sshcalls) -ge 1 ]] && pass "$name: the VPS was really asked" || fail "$name: no ssh call, the files were not checked"
}
s_unstarted_db() { seed '{"projects":[{"uuid":"p-1","name":"app-alpha"}],"dbs":[{"uuid":"d-1","name":"app-alpha-db","project_uuid":"p-1","server_uuid":"srv-alpha","status":"exited:unhealthy","started_at":null,"postgres_user":"postgres","postgres_db":"app","postgres_password":"x"}]}'; }
sc_unstarted() { # a database that never started, files missing on the VPS: still refused before any write
  s_unstarted_db; sc_vps "refuse: database exists but never started, baseline files missing on the VPS" archive-wal init-app-role.sh walg.env
}
sc_ran_without_backup() { # NAME STATUS STARTED_AT: the database already ran and has no /opt/app-backup storage; the VPS files are all there
  seed "{\"projects\":[{\"uuid\":\"p-1\",\"name\":\"app-alpha\"}],\"dbs\":[{\"uuid\":\"d-1\",\"name\":\"app-alpha-db\",\"project_uuid\":\"p-1\",\"server_uuid\":\"srv-alpha\",\"status\":\"$2\",\"started_at\":$3,\"postgres_user\":\"postgres\",\"postgres_db\":\"app\",\"postgres_password\":\"x\"}]}"
  ra r
  refused "$1" 'backup'
  dump; [[ $(J '.dbs[0].started_at') == "$(jq -r -n "$3")" && $(J '[.dbstor[]?|.file|length]|add // 0') -eq 0 && $(J '[.dbenvs[][]]|length') -eq 0 ]] && pass "$1: the database was left as it was" || fail "$1: database touched"
}

capi() { # METHOD PATH BODY: Coolify call to this scenario's fake; prints "HTTP_CODE BODY"
  curl -s --max-time 10 -w ' %{http_code}' -X "$1" -H "Authorization: Bearer $CTOK" -d "${3:-}" "http://127.0.0.1:$PORT/coolify/api/v1$2" | sed -E 's/^(.*) ([0-9]{3})$/\2 \1/'
}
sc_fake() { # the fake behaves like Coolify 4.7.10 where the database setup depends on it (DatabasesController)
  local pu du b r
  pu="$(capi POST /projects '{"name":"p"}' | cut -d' ' -f2- | jq -r .uuid)"
  b="\"project_uuid\":\"$pu\",\"server_uuid\":\"srv-alpha\",\"environment_name\":\"production\""
  [[ $(capi POST /databases/postgresql "{$b,\"postgres_conf\":\"listen_addresses = '*'\"}" | cut -c1-3) == 422 ]] && pass "fake: postgres_conf that is not base64 is rejected (422)" || fail "fake: plain postgres_conf accepted"
  [[ $(capi POST /databases/postgresql "{$b,\"is_runtime\":true}" | cut -c1-3) == 422 ]] && pass "fake: unknown database field is rejected (422)" || fail "fake: unknown database field accepted"
  du="$(capi POST /databases/postgresql "{$b,\"postgres_db\":\"app\",\"postgres_conf\":\"$(printf 'archive_mode = on\n' | base64 -w0)\"}" | cut -d' ' -f2- | jq -r .uuid)"
  r="$(capi GET /databases/$du/storages)"
  [[ $(echo "${r#* }" | jq -r '[.persistent_storages[].mount_path]|join(",")') == /var/lib/postgresql && $(echo "${r#* }" | jq '.file_storages|length') -eq 0 ]] \
    && pass "fake: a new database already has Coolify's own data volume, nothing else" || fail "fake: default storage" "$r"
  dump; [[ $(J '.dbs[0].postgres_password|length') -ge 24 && $(J '.dbs[0].postgres_conf') == "archive_mode = on" ]] && pass "fake: Coolify makes the superuser password, postgres_conf is stored decoded" || fail "fake: generated password or decoded conf"
  r="$(capi GET /databases/$du)"; echo "${r#* }" | jq -e 'has("postgres_password")|not' >/dev/null && echo "${r#* }" | jq -e 'has("postgres_conf")|not' >/dev/null \
    && pass "fake: password and postgres_conf are hidden without read:sensitive" || fail "fake: secrets visible" "$r"
  [[ $(capi POST /databases/$du/storages '{"type":"file","is_directory":true,"fs_path":"/opt/app-backup/mount","mount_path":"/opt/app-backup","name":"x"}' | cut -c1-3) == 422 \
    && $(capi POST /databases/$du/storages '{"type":"file","is_host_file":true,"mount_path":"/x"}' | cut -c1-3) == 422 \
    && $(capi POST /databases/$du/storages '{"type":"file","is_directory":true,"is_host_file":true,"fs_path":"/a","mount_path":"/x"}' | cut -c1-3) == 422 \
    && $(capi POST /databases/$du/storages '{"type":"file","is_host_file":true,"fs_path":"/a/../b","mount_path":"/x"}' | cut -c1-3) == 422 ]] \
    && pass "fake: storage with an unknown field, a host file without fs_path, directory and host file at once, or .. in the path: 422" || fail "fake: storage validation"
  capi POST /databases/$du/storages '{"type":"file","is_directory":true,"fs_path":"/opt/app-backup/mount","mount_path":"/opt/app-backup"}' >/dev/null
  capi POST /databases/$du/envs '{"key":"APP_DB_PASSWORD","value":"abcdefghijklmnopqrstuvwxyz"}' >/dev/null
  [[ $(capi POST /databases/$du/envs '{"key":"APP_DB_PASSWORD","value":"x"}' | cut -c1-3) == 409 ]] && pass "fake: a second POST of a database variable is a 409" || fail "fake: duplicate variable"
  r="$(capi GET /databases/$du/envs)"; [[ $(echo "${r#* }" | jq -r '.[0].key') == APP_DB_PASSWORD && $(echo "${r#* }" | jq '.[0]|has("value")') == false ]] && pass "fake: database variable values are hidden without read:sensitive" || fail "fake: variable value visible" "$r"
  r="$(capi GET /databases/$du/storages)"; [[ $(echo "${r#* }" | jq -r '.file_storages[0]|"\(.fs_path) \(.mount_path) \(.is_directory)"') == "/opt/app-backup/mount /opt/app-backup true" ]] && pass "fake: a created storage shows up in GET storages" || fail "fake: storage not listed" "$r"
}

sc_renamed() { # GitHub answers GET for the old name with the renamed repo: the name is free
  seedmod '{repos: (.repos + {"example-owner/app-gamma": {"full_name":"example-owner/app-gamma","private":true,"default_branch":"main","template_repository":{"full_name":"example-owner/app-template"}}}),
    redirects: {"example-owner/app-alpha": "example-owner/app-gamma"}}'
  ra r
  dump
  [[ $RC -eq 0 && $(J '[.log[]|select(.write and (.path|contains("gamma")))]|length') -eq 0 \
    && $(J '[.log[]|select(.write and .path=="repos/example-owner/app-template/generate")]|length') -eq 1 ]] \
    && pass "renamed old repo: the old name counts as missing, repo generated, the renamed repo untouched" \
    || fail "renamed old repo" "rc=$RC $(lastl "$OUTF")"
  vpass "renamed old repo: the new app is complete"
}

sc_deployfail() { # first deployment fails: command fails, points at the logs; a rerun deploys again
  ctl '{"deploy_result":"failed"}'; ra r
  local msg=0; grep -qi 'log' "$OUTF" && grep -q "127.0.0.1:$PORT" "$OUTF" && msg=1
  [[ $RC -ne 0 ]] && pass "failed deployment fails the command" || fail "failed deployment fails the command" "rc=0"
  [[ $msg -eq 1 ]] && pass "failed deployment: error says where the logs are" || fail "failed deployment: no pointer to logs" "$(lastl "$OUTF")"
  ctl '{"deploy_result":"finished"}'; ra again
  dump
  [[ $RC -eq 0 && $(J '.deps|length') -eq 2 ]] && pass "after a failed deployment a rerun deploys again" || fail "rerun after failed deployment" "rc=$RC deps=$(J '.deps|length')"
}

sc_dbrecreated() { # database and DATABASE_URL deleted after a finished deployment: new database, app deployed again
  ra first; [[ $RC -eq 0 ]] || { fail "recreated database: first run" "$(lastl "$OUTF")"; return; }
  seedmod '{dbs: [], dbstor: {}, dbenvs: {}, dbmeta: {}, envs: (.envs | map_values(map(select(.key != "DATABASE_URL"))))}'
  ra again; dump
  [[ $RC -eq 0 && $(J '.dbs|length') -eq 1 && $(J '.deps|length') -eq 2 ]] \
    && pass "recreated database: new database, new DATABASE_URL and the app deployed again" || fail "recreated database" "rc=$RC dbs=$(J '.dbs|length') deps=$(J '.deps|length') $(lastl "$OUTF")"
  vpass "recreated database: the app is complete again"
  ra third; dump
  [[ $RC -eq 0 && $(J '.deps|length') -eq 2 ]] && pass "recreated database: a later run deploys nothing" || fail "recreated database: rerun deployed" "rc=$RC deps=$(J '.deps|length')"
  # cut off after the new database started, before the app was deployed: a rerun still deploys
  seedmod '{dbs: [], dbstor: {}, dbenvs: {}, dbmeta: {}, envs: (.envs | map_values(map(select(.key != "DATABASE_URL"))))}'
  ctl '{"deploy_result":"failed"}'; ra cut
  ctl '{"deploy_result":"finished"}'; ra resume; dump
  [[ $RC -eq 0 && $(J '.deps|length') -eq 4 && $(J '[.deps[]|select(.status=="finished")]|length') -eq 3 ]] \
    && pass "recreated database, interrupted before the app deployed: the next run deploys it" || fail "recreated database: resume" "rc=$RC deps=$(J '[.deps[].status]|join(",")')"
}
sc_notready() { ctl '{"ready":503}'; ra r; [[ $RC -ne 0 ]] && pass "app address not answering: command fails (FR-008)" || fail "not ready must fail" "rc=0"; }
sc_dbsick() { ctl '{"db_healthy":false}'; ra r; dump
  [[ $RC -ne 0 && $(J '.deps|length') -eq 0 ]] && pass "database never healthy: command fails and nothing is deployed" || fail "unhealthy database" "rc=$RC $(lastl "$OUTF")"; }
sc_validname() { # boundaries of the name rule
  APPS="{\"$1\":{\"ip\":\"192.0.2.10\"}}"; seed "{\"servers\":$(srvs "$1")}"; APP="$1"
  ra r; [[ $RC -eq 0 ]] && vpass "valid name '${1:0:10}...' (${#1} chars) is accepted and complete" || fail "valid name ${#1} chars accepted" "$(lastl "$OUTF")"
}

# ---------------------------------------------------------------- launch
scen happy sc_happy
scen adopt sc_adopt
scen damaged sc_damaged
scen recreated sc_recreated
scen repair sc_repair
scen renamed sc_renamed
scen deployfail sc_deployfail
scen notready sc_notready
scen dbrecreated sc_dbrecreated
scen dbsick sc_dbsick
scen valid-1 sc_validname a
scen valid-40 sc_validname "a$(printf 'b%.0s' {1..38})1"
scen fake sc_fake
scen vps-nofiles sc_vps "refuse: baseline files missing on the VPS (all three): hint to run baseline.yml, zero writes" archive-wal init-app-role.sh walg.env
scen vps-noarchive sc_vps "refuse: archive-wal missing on the VPS" archive-wal
scen vps-noinit sc_vps "refuse: init-app-role.sh missing on the VPS" init-app-role.sh
scen vps-nowalg sc_vps "refuse: walg.env missing on the VPS" walg.env
scen vps-nodir sc_vps "refuse: no /opt/app-backup/mount on the VPS at all" NODIR
scen vps-unstarted sc_unstarted
scen db-ran-running sc_ran_without_backup "refuse: database already running without the /opt/app-backup storage" "running:healthy" null
scen db-ran-stopped sc_ran_without_backup "refuse: database stopped after it ran, without the /opt/app-backup storage" "exited:unhealthy" '"2026-12-01T10:00:00Z"'
rf() { local n=$1; shift; scen "$n" refuse "$@"; }
scen r-nolimit-two refuse "refuse: no -l with two apps in the inventory" "." s_nolimit NOL
scen r-nolimit-one refuse "refuse: no -l with a single app in the inventory" "." s_nolimit_one NOL
scen r-twohosts refuse "refuse: two hosts (-l alpha,beta)" "." s_nolimit -l alpha,beta
rf r-noserver "refuse: no Coolify server of that name" "alpha" s_noserver
rf r-twoservers "refuse: two Coolify servers of that name" "alpha" s_twoservers
rf r-ip "refuse: Coolify server address differs from the inventory" "192.0.2" s_ipmismatch
rf r-unreach "refuse: Coolify server unreachable" "alpha" s_unreachable
rf r-unusable "refuse: Coolify server not usable" "alpha" s_unusable
rf r-repo1 "refuse: existing repo not generated from the template" "app-alpha" s_repo_plain
rf r-repo2 "refuse: existing repo generated from another template" "app-alpha" s_repo_other
rf r-repo3 "refuse: existing repo is public" "private: False" s_repo_public
rf r-app2 "refuse: existing Coolify application without this app's address" "add that domain" s_app_otherdomain
rf r-tpl1 "refuse: app-template is not marked as a template" "template" s_nottemplate
rf r-tpl2 "refuse: app-template not visible to gh" "template" s_tplinvisible
rf r-dns1 "refuse: foreign A record (other IP, no comment)" "alpha-app" s_dns_foreign
rf r-dns2 "refuse: foreign A record (someone else's comment)" "alpha-app" s_dns_comment
rf r-dns3 "refuse: CNAME even with our comment" "alpha-app" s_dns_cname
rf r-dns4 "refuse: CNAME of someone else" "alpha-app" s_dns_cname2
rf r-dns5 "refuse: two records for the name" "alpha-app" s_dns_two
rf r-zone "refuse: Cloudflare zone not visible to the token" "example.com" s_nozone
rf r-dom1 "refuse: domain used by another Coolify application" "alpha-app" s_domain_used1
rf r-dom2 "refuse: domain in a list of domains of another application" "alpha-app" s_domain_used2
rf r-dup1 "refuse: two Coolify projects of that name" "app-alpha" s_dup_projects
rf r-dup2 "refuse: two Coolify deploy keys of that name" "app-alpha" s_dup_keys
rf r-dup3 "refuse: two Coolify applications of that name" "app-alpha" s_dup_apps
rf r-dup4 "refuse: two Coolify databases of that name" "app-alpha" s_dup_dbs
rf r-app1 "refuse: existing Coolify application of that name uses another repository" "app-alpha" s_app_wrongrepo
rf r-db1 "refuse: existing database of that name lives in another project or server" "app-alpha" s_db_elsewhere
rf r-cf "refuse: Cloudflare rejects the token" "." s_cf_reject
rf r-co "refuse: Coolify rejects the token" "." s_coolify_reject
rf r-gh "refuse: gh is not logged in" "gh" s_gh_out
scen r-plain sc_refuse_secrets "refuse: plain-text secrets.yml" "encrypt" "$SEC_OK" plain
scen r-notok1 sc_refuse_secrets "refuse: no coolify_api_token" "coolify_api_token" "cloudflare_api_token: \"$FTOK\""
scen r-notok2 sc_refuse_secrets "refuse: empty coolify_api_token" "coolify_api_token" "coolify_api_token: \"\"
cloudflare_api_token: \"$FTOK\""
scen r-notok3 sc_refuse_secrets "refuse: no cloudflare_api_token" "cloudflare_api_token" "coolify_api_token: \"$CTOK\""
scen r-notok4 sc_refuse_secrets "refuse: empty cloudflare_api_token" "cloudflare_api_token" "coolify_api_token: \"$CTOK\"
cloudflare_api_token: \"\""
for nm in Alpha 1alpha al_pha alpha- al.pha localhost "$(printf 'a%.0s' {1..41})"; do scen "r-name-${nm:0:8}" sc_refuse_badname "$nm"; done

# the baseline run decides how many write steps there are to interrupt
grep -qx happy "$ORDER" && for _ in $(seq 600); do [[ -f $TMP/base.n ]] && break; sleep 0.5; done
N="$(cat "$TMP/base.n" 2>/dev/null || echo 0)"
EARLY=0; if grep -qx happy "$ORDER" && [[ $N -lt 12 ]]; then echo "FAIL resume: baseline run has only $N writes"; EARLY=1; fi
for i in $(seq 1 "$N"); do for mode in before after; do scen "resume-$(printf %02d "$i")-$mode" sc_resume "$i" "$mode"; done; done
wait

# ---------------------------------------------------------------- report
FAILS=$EARLY
for n in $(cat "$ORDER"); do cat "$RES/$n"; done | sed '/^$/d' >"$TMP/all.txt"
cat "$TMP/all.txt"
FAILS=$((FAILS + $(grep -c '^FAIL' "$TMP/all.txt")))
[[ -s $TMP/all.txt ]] || { echo "FAIL no test produced a result"; FAILS=$((FAILS + 1)); }
# every scenario must have reported something
for n in $(cat "$ORDER"); do [[ -s "$RES/$n" ]] || { echo "FAIL scenario $n produced no result"; FAILS=$((FAILS + 1)); }; done
if grep -rqF -e "$CTOK" -e "$FTOK" -e "$VPW" -e "$BSENT" "$OUT" "$TMP"/ssh-*/calls; then echo "FAIL a token, the vault password or the content of walg.env appears in the output of some run or in an ssh call"; FAILS=$((FAILS + 1))
else echo "PASS no token or vault password in the output of any run ($(ls "$OUT" | wc -l) runs)"; fi
SHM_AFTER="$(ls /dev/shm 2>/dev/null | sort)"
if [[ "$SHM_BEFORE" == "$SHM_AFTER" ]]; then echo "PASS nothing left in /dev/shm"; else echo "FAIL left in /dev/shm: $(comm -13 <(echo "$SHM_BEFORE") <(echo "$SHM_AFTER") | tr '\n' ' ')"; FAILS=$((FAILS + 1)); fi
echo
if [[ $FAILS -eq 0 ]]; then echo "ALL NEW-APP CHECKS PASSED"; else echo "$FAILS NEW-APP CHECK(S) FAILED"; exit 1; fi
