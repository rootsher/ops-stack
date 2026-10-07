#!/usr/bin/env bash
# Offline test of ops-backup: real restic with a local repository, fake docker, no root.
# Needs restic on PATH (or RESTIC_DIR). Checks setup, run, drill, restore on an empty machine and the refusals.
set -uo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAILS=0
ok() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; FAILS=$((FAILS + 1)); fi; }
mkdir -p "$T/bin"
cat >"$T/bin/docker" <<'D'
#!/usr/bin/env bash
echo "$*" >>"$T/docker.log"
case "$*" in
  "ps -q"*) [[ -e $T/nodb ]] || echo db1 ;;
  *pg_dump*) [[ ! -e $T/dumpfail ]] || exit 1; echo THE-DUMP ;;
  *"pg_restore -l"*) grep -q THE-DUMP && echo "1; TABLE DATA public private_keys coolify" ;;
  *"pg_restore -U"*) cat >"$T/restored-db" ;;
  *psql*) cat "$T/rows" ;;
  "inspect"*) echo postgres:15 ;;
  "volume inspect coolify_coolify-db") [[ -e $T/hasdb ]] ;;
  "volume inspect"*) echo "$T/vol" ;;
esac
D
chmod +x "$T/bin/docker"
export T PATH="$T/bin:${RESTIC_DIR:+$RESTIC_DIR:}$PATH" OPS_BACKUP_TEST=1 SUDO_USER="$USER" \
  OPS_BACKUP_CONF="$T/etc/env" OPS_BACKUP_RUN="$T/run" OPS_BACKUP_STATE="$T/state" OPS_HOME="$T/home"
FILES="repo/coolify/.env repo/coolify/tunnel-credentials.json repo/terraform/terraform.tfstate repo/terraform/terraform.tfvars
repo/ansible/secrets.yml home/.config/ops-stack/vault-pass home/.ssh/id_ed25519_vps"
clone() { mkdir -p "$T/repo"/{terraform,ansible,coolify} "$T/home" "$T/vol"; cp -r "$SRC" "$T/repo/backup"; }
clone
for f in $FILES; do mkdir -p "$T/${f%/*}"; echo "content of $f" >"$T/$f"; done
KEY="$(openssl rand -base64 32)"
printf 'APP_KEY=base64:%s\nTUNNEL_UID=1\nTUNNEL_GID=1\n' "$KEY" >"$T/repo/coolify/.env"
echo keyfile >"$T/vol/ssh-key"
row() { python3 -c 'import base64,hashlib,hmac,json,sys
k=base64.b64decode(sys.argv[1]);iv,v="aXY=","dmFsdWU="
print(base64.b64encode(json.dumps({"iv":iv,"value":v,"mac":hmac.new(k,(iv+v).encode(),hashlib.sha256).hexdigest()}).encode()).decode())' "$1"; }
row "$KEY" >"$T/rows"
B="$T/repo/backup/ops-backup"
mkdir "$T/b2"

printf '%s\n\n\n' "$T/b2" | "$B" setup >"$T/o1" 2>&1; rc=$?
ok "setup: backup and drill succeed" '[[ $rc -eq 0 ]] && grep -q "drill passed" "$T/o1"'
[[ $rc -eq 0 ]] || cat "$T/o1"
PW="$(sed -n 's/.*backup password: //p' "$T/o1")"
ok "setup: password is shown once and the configuration is private" '[[ ${#PW} -ge 32 && $(stat -c %a "$T/etc/env") == 600 ]]'
ok "nothing readable is left in the run directory" '[[ ! -e $T/run ]]'
ok "the repository holds no plain text" '! grep -rqa "content of repo" "$T/b2"'
"$B" run >"$T/o2" 2>&1; ok "run: succeeds" "[[ $? -eq 0 ]]"
touch "$T/dumpfail"; "$B" run >"$T/o3" 2>&1; rc=$?; rm "$T/dumpfail"
n="$("$B" list | grep -c ops-stack)"
ok "run: a failed dump fails and stores nothing" '[[ $rc -ne 0 ]] && ! grep -q "backup done" "$T/o3" && [[ $n -le 2 ]]'
ok "run: no alert while the last backup is recent" '! grep -q "no successful backup" "$T/o3"'
echo 1 >"$T/state/last-ok"; touch "$T/nodb"; "$B" run >"$T/o4" 2>&1; rm "$T/nodb"
ok "run: an old last backup raises the alert" 'grep -q "no successful backup" "$T/o4"'
cp "$T/rows" "$T/rows.ok"; row "$(openssl rand -base64 32)" >"$T/rows"; "$B" drill >"$T/o5" 2>&1; rc=$?; cp "$T/rows.ok" "$T/rows"
ok "drill: a wrong APP_KEY is detected" '[[ $rc -ne 0 ]] && grep -q "does not match" "$T/o5"'

restore() { printf '%s\n%s\n' "$T/b2" "$1" | "$B" restore >"$T/o6" 2>&1; }
restore "$PW"; ok "restore: refuses to overwrite existing files" '[[ $? -ne 0 ]] && grep -q "never overwrites" "$T/o6"'
mkdir "$T/old"; mv "$T/repo" "$T/home" "$T/vol" "$T/etc" "$T/old/"; clone
restore wrong; ok "restore: wrong password changes nothing" 'grep -q "wrong backup password" "$T/o6" && [[ ! -e $T/repo/coolify/.env ]]'
touch "$T/hasdb"; restore "$PW"; ok "restore: refuses when a Coolify database exists" 'grep -q "already exists" "$T/o6" && [[ ! -e $T/repo/coolify/.env ]]'; rm "$T/hasdb"
restore "$PW"; rc=$?
ok "restore: succeeds on an empty machine" "[[ $rc -eq 0 ]]"; [[ $rc -eq 0 ]] || cat "$T/o6"
bad=""; for f in $FILES; do [[ $f == *coolify/.env ]] || cmp -s "$T/$f" "$T/old/$f" || bad+="$f "; [[ $(stat -c %a "$T/$f" 2>/dev/null) == 600 ]] || bad+="$f(mode) "; done
ok "restore: every file is back, private ${bad}" '[[ -z $bad ]]'
ok "restore: APP_KEY is back and the tunnel runs as this user" 'grep -qF "$KEY" "$T/repo/coolify/.env" && grep -q "^TUNNEL_UID=$(id -u)$" "$T/repo/coolify/.env"'
ok "restore: database and Coolify volume are back" 'grep -q THE-DUMP "$T/restored-db" && cmp -s "$T/vol/ssh-key" "$T/old/vol/ssh-key"'
ok "the password never reaches docker arguments" '! grep -qF "$PW" "$T/docker.log"'
echo; ((FAILS == 0)) && echo "ALL BACKUP CHECKS PASSED" || { echo "$FAILS CHECK(S) FAILED"; exit 1; }
