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
esac
D
chmod +x "$T/bin/docker"
export T PATH="$T/bin:${RESTIC_DIR:+$RESTIC_DIR:}$PATH" OPS_BACKUP_TEST=1 SUDO_USER="$USER" \
  OPS_BACKUP_CONF="$T/etc/env" OPS_BACKUP_RUN="$T/run" OPS_BACKUP_STATE="$T/state"
clone() { mkdir -p "$T/repo/coolify"; cp "$SRC/../coolify/init-env.sh" "$T/repo/coolify/"; cp -r "$SRC" "$T/repo/backup"; }
clone
KEY="base64:$(openssl rand -base64 32)"
printf 'APP_KEY=%s\nDB_PASSWORD=old-db-password\n' "$KEY" >"$T/repo/coolify/.env"
row() { python3 -c 'import base64,hashlib,hmac,json,sys
k=base64.b64decode(sys.argv[1].removeprefix("base64:"));iv,v="aXY=","dmFsdWU="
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
ok "the repository holds no plain text" '! grep -rqa "THE-DUMP" "$T/b2"'
(set -a; . "$T/etc/env"; restic ls latest --json | jq -r "select(.type==\"file\")|.name" | sort | tr "\n" " ") >"$T/names"
ok "the backup holds only the database dump: no APP_KEY, no key files" '[[ $(cat "$T/names") == "coolify.dump postgres-image " ]]'
"$B" setup </dev/null >"$T/o1b" 2>&1; ok "setup again: asks nothing, keeps the password" "[[ $? -eq 0 ]] && ! grep -q 'backup password' '$T/o1b'"
"$B" run >"$T/o2" 2>&1; ok "run: succeeds" "[[ $? -eq 0 ]]"
touch "$T/dumpfail"; "$B" run >"$T/o3" 2>&1; rc=$?; rm "$T/dumpfail"
ok "run: a failed dump fails and stores nothing" '[[ $rc -ne 0 ]] && ! grep -q "backup done" "$T/o3"'
ok "run: no alert while the last backup is recent" '! grep -q "no successful backup" "$T/o3"'
echo 1 >"$T/state/last-ok"; touch "$T/nodb"; "$B" run >"$T/o4" 2>&1; rm "$T/nodb"
ok "run: an old last backup raises the alert" 'grep -q "no successful backup" "$T/o4"'
echo "$KEY" | "$B" drill >"$T/o5" 2>&1; ok "drill: the right APP_KEY from KeePassXC passes" "[[ $? -eq 0 ]]"
WRONG="base64:$(openssl rand -base64 32)"
echo "$WRONG" | "$B" drill >"$T/o5" 2>&1; rc=$?
ok "drill: a wrong APP_KEY is detected" '[[ $rc -ne 0 ]] && grep -q "does not match" "$T/o5"'

restore() { printf '%s\n%s\n%s\n' "$T/b2" "$1" "$2" | "$B" restore >"$T/o6" 2>&1; }
restore "$PW" "$KEY"; ok "restore: refuses to overwrite an existing .env" '[[ $? -ne 0 ]] && grep -q "never overwrites" "$T/o6"'
rm -rf "${T:?}/repo" "${T:?}/etc"; clone
restore wrong "$KEY"; ok "restore: wrong backup password changes nothing" 'grep -q "wrong backup password" "$T/o6" && [[ ! -e $T/repo/coolify/.env ]]'
restore "$PW" "nonsense"; ok "restore: malformed APP_KEY changes nothing" 'grep -q "not an APP_KEY" "$T/o6" && [[ ! -e $T/repo/coolify/.env ]]'
touch "$T/hasdb"; restore "$PW" "$KEY"; ok "restore: refuses when a Coolify database exists" 'grep -q "already exists" "$T/o6" && [[ ! -e $T/repo/coolify/.env ]]'; rm "$T/hasdb"
restore "$PW" "$KEY"; rc=$?
ok "restore: succeeds on an empty machine" "[[ $rc -eq 0 ]]"; [[ $rc -eq 0 ]] || cat "$T/o6"
E="$T/repo/coolify/.env"
ok "restore: old APP_KEY once, other values new, file private" '[[ $(grep -c "^APP_KEY=" "$E") -eq 1 ]] && grep -qxF "APP_KEY=$KEY" "$E" && grep -q "^DB_PASSWORD=.\{32,\}" "$E" && ! grep -q old-db-password "$E" && [[ $(stat -c %a "$E") == 600 ]]'
ok "restore: the database is loaded" 'grep -q THE-DUMP "$T/restored-db"'
ok "no password or APP_KEY in docker arguments" '! grep -qF -e "$PW" -e "$KEY" "$T/docker.log"'
echo; ((FAILS == 0)) && echo "ALL BACKUP CHECKS PASSED" || { echo "$FAILS CHECK(S) FAILED"; exit 1; }
