#!/usr/bin/env bash
# Acceptance test of the `app-backup` command on a real PostgreSQL 18 container.
# Expectations come only from specs/4-postgres-backups: spec.md, contracts/app-backup-cli.md,
# contracts/database-setup.md.
#
# Run as root on a Docker host (a VPS that also runs a real app is fine):
#   sudo APP_BACKUP=/path/to/app-backup MOUNT_SRC=/path/to/built/files ansible/tests/app-backup.sh
# MOUNT_SRC holds: wal-g walg archive-wal init-app-role.sh ca-certificates.crt
#
# The test only touches what it creates: its own temp dir, network, volumes and containers named
# app-backup-test-*, plus the fixed names app-backup-restore and app-backup-before-* (it refuses to
# start when those already exist). Everything is removed in a trap.
set -uo pipefail

IMG="${PG_IMAGE:-postgres:18.7-trixie}"

die() { echo "ERROR: $*" >&2; exit 2; }
[[ $EUID -eq 0 ]] || die "run as root"
: "${APP_BACKUP:?set APP_BACKUP to the app-backup script}"
: "${MOUNT_SRC:?set MOUNT_SRC to the directory with the built files}"
for c in docker gpg find xargs timeout openssl; do command -v "$c" >/dev/null || die "missing tool: $c"; done
APP_BACKUP="$(realpath "$APP_BACKUP")"
MOUNT_SRC="$(realpath "$MOUNT_SRC")"
[[ -f $APP_BACKUP ]] || die "APP_BACKUP is not a file"
for f in wal-g walg archive-wal init-app-role.sh ca-certificates.crt; do
  [[ -f $MOUNT_SRC/$f ]] || die "MOUNT_SRC lacks $f"
done
ABCMD=("$APP_BACKUP")
[[ -x $APP_BACKUP ]] || ABCMD=(bash "$APP_BACKUP")

# Never start over fixed names that something else may own.
if docker ps -a --format '{{.Names}}' | grep -qE '^app-backup-restore$'; then die "container app-backup-restore exists"; fi
if docker volume ls -q | grep -qE '^app-backup-(restore|before-)'; then die "volume app-backup-restore or app-backup-before-* exists"; fi
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null || die "cannot get image $IMG"

# ---------------------------------------------------------------- bookkeeping
FAILS=0 PASSES=0
pass() { echo "PASS $1"; PASSES=$((PASSES + 1)); }
fail() { echo "FAIL $1${2:+: $2}"; FAILS=$((FAILS + 1)); }
skip() { echo "SKIP $1${2:+: $2}"; }
# ck NAME CMD...: pass when the command succeeds.
ck() { local n=$1; shift; if "$@"; then pass "$n"; else fail "$n"; fi; }
rnd() { head -c 200 /dev/urandom | tr -dc 'a-z0-9' | head -c "${1:-12}"; }
snip() { tr '\n' ' ' <<<"$1" | cut -c1-300; }

RND="$(rnd 8)"
TMP="$(mktemp -d /var/tmp/app-backup-test.XXXXXX)"
chmod 0700 "$TMP"
AHOME="$TMP/home"
MOUNT="$AHOME/mount"
STORE="$MOUNT/store"
CONF="$TMP/postgresql.conf"
NET="app-backup-test-net-$RND"
DB="app-backup-test-db-$RND"
VOL="app-backup-test-vol-$RND"
RESTORE=app-backup-restore
NAMES=("$DB")           # extra containers to remove
VOLS=("$VOL")           # extra volumes to remove
S_CONT0="$(docker ps -aq | sort)"
S_VOL0="$(docker volume ls -q | sort)"
CLEAN_FIXED=1
POLLER=""

new_containers() {
  local id
  for id in $(docker ps -aq); do
    grep -qx "$id" <<<"$S_CONT0" && continue
    echo "$id"
  done
}
ours_containers() {
  local id info
  for id in $(new_containers); do
    info="$(docker inspect -f '{{.Name}} {{range .Mounts}}{{.Source}} {{end}}' "$id" 2>/dev/null)"
    if [[ $info == /app-backup-* || $info == *"$TMP"* ]]; then echo "$id"; fi
  done
}
cleanup() {
  set +e
  [[ -n $POLLER ]] && kill "$POLLER" 2>/dev/null
  local id v
  for id in $(ours_containers); do docker rm -fv "$id" >/dev/null 2>&1; done
  for id in "${NAMES[@]}"; do docker rm -fv "$id" >/dev/null 2>&1; done
  if ((CLEAN_FIXED)); then
    for v in $(docker volume ls -q | grep -E '^app-backup-(restore|before-)'); do
      grep -qx "$v" <<<"$S_VOL0" || docker volume rm -f "$v" >/dev/null 2>&1
    done
  fi
  for v in "${VOLS[@]}"; do docker volume rm -f "$v" >/dev/null 2>&1; done
  docker network rm "$NET" >/dev/null 2>&1
  gpgconf --homedir "$TMP/gnupg" --kill all >/dev/null 2>&1
  gpgconf --homedir "$TMP/gnupg2" --kill all >/dev/null 2>&1
  rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# ---------------------------------------------------------------- fixtures
mkdir -m 0700 "$AHOME" "$TMP/gnupg" "$TMP/gnupg2"
mkdir -m 0755 "$MOUNT"
for f in wal-g walg archive-wal init-app-role.sh; do install -m 0755 -o root -g root "$MOUNT_SRC/$f" "$MOUNT/$f"; done
install -m 0644 "$MOUNT_SRC/ca-certificates.crt" "$MOUNT/ca-certificates.crt"
mkdir -m 0755 "$STORE"
chown 999:999 "$STORE"

genkey() { # homedir uid-name out-public out-private
  gpg --homedir "$1" --batch --quiet --pinentry-mode loopback --passphrase '' \
    --quick-gen-key "$2 <$2@invalid>" rsa4096 encr never >/dev/null 2>&1
  gpg --homedir "$1" --batch --armor --export >"$3"
  gpg --homedir "$1" --batch --pinentry-mode loopback --passphrase '' --armor --export-secret-keys >"$4"
}
genkey "$TMP/gnupg" "app-backup-test-$RND" "$TMP/public.asc" "$TMP/priv.asc"
genkey "$TMP/gnupg2" "app-backup-other-$RND" "$TMP/public2.asc" "$TMP/priv2.asc"
install -m 0644 "$TMP/public.asc" "$MOUNT/public.asc"
printf 'APP_BACKUP_STORE=file:///opt/app-backup/store\n' >"$MOUNT/walg.env"
chown root:999 "$MOUNT/walg.env"
chmod 0640 "$MOUNT/walg.env"
cat >"$CONF" <<'EOF'
listen_addresses = '*'
archive_mode = on
archive_timeout = 60
archive_command = '/opt/app-backup/archive-wal "%p"'
EOF
chmod 0644 "$CONF"
PRIV="$TMP/priv.asc"
PRIV2="$TMP/priv2.asc"
# Two body lines of the throwaway private key serve as leak markers.
# From the end: the beginning repeats the public key.
K1="$(tail -n 12 "$PRIV" | head -n 1)"
K2="$(tail -n 16 "$PRIV" | head -n 1)"
[[ ${#K1} -gt 20 && ${#K2} -gt 20 ]] || die "could not generate the throwaway key"

APP_PW="$(rnd 24)"
PG_PW="$(rnd 24)"
STALE_APP="stale$(rnd 16)"
STALE_PG="stale$(rnd 16)"
PLAIN="PLAINMARKER_$(rnd 16)"
A_ROW="A_$(rnd 10)"
B_ROW="B_$(rnd 10)"
D0_ROW="D0_$(rnd 10)"

export APP_BACKUP_HOME="$AHOME"

# Secrets that must never show up in command output or in the process list.
printf '%s\n%s\n%s\n%s\n' "$APP_PW" "$PG_PW" "$K1" "$K2" >"$TMP/secrets.txt"
chmod 0600 "$TMP/secrets.txt"
: >"$TMP/ps.hits"
(while :; do ps -eo args= 2>/dev/null | grep -F -f "$TMP/secrets.txt" | grep -vE '^grep -|sh -c grep -rlF|^xargs -0 -r grep' >>"$TMP/ps.hits"; sleep 0.3; done) &
POLLER=$!

# Baseline of tmpfs-like places for the leftover-file check (after gpg created its sockets).
snap_files() { find /run /dev/shm /tmp /var/tmp -maxdepth 3 -not -path "$TMP*" -not -path '/run/user/*' 2>/dev/null | sort; }
snap_files >"$TMP/files.base"

# ---------------------------------------------------------------- helpers
OUT="" ERR="" RC=0 DUR=0
# ab ARGS...: run app-backup; stdin comes from $AB_IN (default /dev/null).
ab() {
  local t0=$SECONDS
  timeout 900 "${ABCMD[@]}" "$@" <"${AB_IN:-/dev/null}" >"$TMP/o" 2>"$TMP/e"
  RC=$?
  DUR=$((SECONDS - t0))
  OUT="$(<"$TMP/o")"
  ERR="$(<"$TMP/e")"
  cat "$TMP/o" "$TMP/e" >>"$TMP/all.out"
}
abk() { AB_IN="${KEY:-$PRIV}" ab "$@"; }   # with the private key on stdin

psqlc() { docker exec "$1" psql -X -U postgres -d app -v ON_ERROR_STOP=1 -Atqc "$2" 2>&1; }
q() { psqlc "$DB" "$1"; }
rq() { psqlc "$RESTORE" "$1"; }
live_fp() {
  echo "$(docker inspect -f '{{.Id}} {{.State.StartedAt}} {{.RestartCount}}' "$DB" 2>&1) $(q "select (select count(*) from t)||':'||(select coalesce(md5(string_agg(note, ',' order by note)), '') from t)")"
}
state_snap() { { docker ps -aq | sort; echo --; docker volume ls -q | sort; echo --; docker network ls -q | sort; }; }
wait_for() { local n=$1 end; shift; end=$((SECONDS + n)); while ((SECONDS < end)); do "$@" && return 0; sleep 2; done; "$@"; }
ready_live() { docker exec "$DB" pg_isready -q -h 127.0.0.1 -U postgres -d app; }
ready_restore() { [[ "$(rq 'select 1')" == 1 ]]; }
sf() { sed -n "s/.* $1=\([^ ]*\).*/\1/p" <<<"$OUT" | head -1; }
store_bases() { find "$STORE/pitr" -name '*_backup_stop_sentinel.json' 2>/dev/null | wc -l; }
store_dumps() { find "$STORE/ltr" -name '*.dump*' 2>/dev/null | wc -l; }
store_wals() { find "$STORE/pitr" -path '*wal_005*' -type f 2>/dev/null | wc -l; }
# WAL-G takes the age from the (plain) metadata of each base backup.
age_bases() {
  local f t
  t="$(date -u -d "$1 hours ago" +%Y-%m-%dT%H:%M:%SZ)"
  for f in "$STORE"/pitr/*/basebackups_005/*/metadata.json; do sed -i -E "s/(\"(start|finish)_time\": *\")[^\"]*/\1$t/g" "$f"; done
}
age_dumps() {
  local h=$1 i=0 f n
  for f in "$STORE"/ltr/*/*.dump*; do
    i=$((i + 1))
    n="$(dirname "$f")/$(date -u -d "$h hours ago - $i seconds" +%Y-%m-%dT%H%M%SZ).dump${f##*.dump}"
    [[ $f == "$n" ]] || mv "$f" "$n"
    touch -d "$h hours ago" "$n"
  done
}
age_wal_pending() { docker exec -u 0 "$DB" sh -c 'cd "$PGDATA/pg_wal" && for r in archive_status/*.ready; do b=${r##*/}; b=${b%.ready}; touch -d "$1" "$r" "$b"; done' sh "$1"; }
wal_ready_count() { docker exec -u 0 "$DB" sh -c 'ls "$PGDATA/pg_wal/archive_status" | grep -c "\.ready$"' 2>/dev/null; }
# Write something, force a WAL switch and wait until the segment is archived.
switch_and_wait() {
  local seg last i
  q "insert into noise values (1)" >/dev/null
  seg="$(q "select pg_walfile_name(pg_switch_wal())")"
  for i in $(seq 1 90); do
    last="$(q "select coalesce(last_archived_wal, '') from pg_stat_archiver")"
    if [[ -n $last && ! $last < $seg ]]; then return 0; fi
    sleep 2
  done
  return 1
}
netpsql() { # network host user password sql -> NRC, NOUT
  NOUT="$(PGPASSWORD="$4" docker run --rm --network "$1" -e PGPASSWORD -e PGCONNECT_TIMEOUT=8 "$IMG" \
    psql -X -w -h "$2" -U "$3" -d app -Atqc "$5" 2>&1)"
  NRC=$?
}
ip_of() { docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$1" 2>/dev/null | awk '{print $1}'; }

STATUS_RE='^app-backup status=(ok|fail) db=[^ ]+ wal_pending=[0-9]+ wal_oldest_pending_s=[0-9]+ base_age_h=[^ ]+ dump_age_h=[^ ]+$'
status_format_ok() { # checks $OUT is one entry in the documented format (reason may sit anywhere)
  local line
  [[ "$(wc -l <<<"$OUT")" -eq 1 ]] || return 1
  line="$(sed -E 's/ reason=[a-z]+//' <<<"$OUT")"
  [[ $line =~ $STATUS_RE ]]
}
# chk_status NAME RC STATUS [REASON_REGEX]
chk_status() {
  local why=""
  ab status
  [[ $RC -eq $2 ]] || why+="rc=$RC "
  [[ "$(sf status)" == "$3" ]] || why+="status=$(sf status) "
  if [[ -n ${4:-} ]]; then [[ "$(sf reason)" =~ $4 ]] || why+="reason=$(sf reason) "; else [[ -z "$(sf reason)" ]] || why+="unexpected reason "; fi
  status_format_ok || why+="format "
  if [[ -z $why ]]; then pass "$1"; else fail "$1" "$why| $(snip "$OUT $ERR")"; fi
}

LEAKS=()
LEAK_CHECKS=0
leak_check() { # label: the private key must not be anywhere after a command ended
  local label=$1 hits ids v mp
  LEAK_CHECKS=$((LEAK_CHECKS + 1))
  hits="$(find /run /dev/shm /tmp /var/tmp -type f -size -2048k -not -path "$TMP/*" -print0 2>/dev/null |
    xargs -0 -r grep -lF -e "$K1" -e "$K2" 2>/dev/null | head -3 | tr '\n' ' ')"
  [[ -z $hits ]] || LEAKS+=("$label: key in files $hits")
  snap_files >"$TMP/files.now"
  hits="$(comm -13 "$TMP/files.base" "$TMP/files.now" | grep -Ei 'app-backup|gpg|gnupg|\.asc|\.key|walg|restore|secret' | head -3 | tr '\n' ' ')"
  [[ -z $hits ]] || LEAKS+=("$label: leftover files $hits")
  ids="$(ours_containers | tr '\n' ' ')"
  if [[ -n $ids ]]; then
    # shellcheck disable=SC2086
    docker inspect $ids 2>/dev/null | grep -qF -e "$K1" -e "$K2" && LEAKS+=("$label: key in docker inspect")
  fi
  hits="$(grep -rlF -e "$K1" -e "$K2" "$AHOME" 2>/dev/null | head -3 | tr '\n' ' ')"
  [[ -z $hits ]] || LEAKS+=("$label: key under APP_BACKUP_HOME $hits")
  for v in "$VOL" $(docker volume ls -q | grep -E '^app-backup-(restore|before-)'); do
    mp="$(docker volume inspect -f '{{.Mountpoint}}' "$v" 2>/dev/null)"
    [[ -d $mp ]] || continue
    hits="$(grep -rlF -e "$K1" -e "$K2" "$mp" 2>/dev/null | head -2 | tr '\n' ' ')"
    [[ -z $hits ]] || LEAKS+=("$label: key in volume $v")
  done
  for v in "$DB" "$RESTORE"; do
    docker exec -u 0 "$v" true >/dev/null 2>&1 || continue
    hits="$(docker exec -u 0 "$v" sh -c 'grep -rlF -e "$1" -e "$2" /run /dev/shm /tmp /var/tmp 2>/dev/null' sh "$K1" "$K2" | head -2 | tr '\n' ' ')"
    [[ -z $hits ]] || LEAKS+=("$label: key inside $v: $hits")
  done
}

# A restore that must fail: fast, nothing left behind, live database untouched.
# restore_fails NAME MAXSECS KEYFILE ARGS...
restore_fails() {
  local name=$1 max=$2 key=$3 why="" before after fp0 fp1
  shift 3
  before="$(state_snap)"; fp0="$(live_fp)"
  AB_IN="$key" ab "$@"
  after="$(state_snap)"; fp1="$(live_fp)"
  [[ $RC -ne 0 ]] || why+="exit 0 "
  [[ $DUR -lt $max ]] || why+="took ${DUR}s "
  [[ $before == "$after" ]] || why+="containers/volumes/networks left behind "
  docker ps -a --format '{{.Names}}' | grep -qx "$RESTORE" && why+="restore container exists "
  docker volume ls -q | grep -qxE "$RESTORE(-work)?" && why+="restore volume exists "
  [[ $fp0 == "$fp1" ]] || why+="live database changed "
  [[ -n "$OUT$ERR" ]] || why+="no message "
  leak_check "$name"
  if [[ -z $why ]]; then pass "$name"; else fail "$name" "$why| $(snip "$OUT $ERR")"; fi
}

NOW_UTC() { date -u +'%Y-%m-%d %H:%M:%S'; }

echo "== app-backup acceptance test (image $IMG, home $AHOME)"
docker network create "$NET" >/dev/null || die "cannot create network"

# ================================================================ 1. no database
# Decoys: label without our mount, and our mount without label. Neither is "the database".
D1="app-backup-test-decoy1-$RND"; D2="app-backup-test-decoy2-$RND"
NAMES+=("$D1" "$D2")
docker run -d --name "$D1" --label coolify.type=database -v "$TMP/decoy:/opt/app-backup" --entrypoint sleep "$IMG" infinity >/dev/null 2>&1
docker run -d --name "$D2" -v "$MOUNT:/opt/app-backup" --entrypoint sleep "$IMG" infinity >/dev/null 2>&1
snap0="$(state_snap)"
why=""
for c in tick base dump status; do
  ab "$c"
  [[ $RC -eq 0 ]] || why+="$c rc=$RC "
  grep -qF 'app-backup: no database' <<<"$OUT"$'\n'"$ERR" || why+="$c no message "
done
[[ -z "$(find "$STORE" -type f 2>/dev/null)" ]] || why+="files written to the store "
[[ "$(state_snap)" == "$snap0" ]] || why+="docker state changed "
if [[ -z $why ]]; then pass "no database: tick/base/dump/status print 'app-backup: no database', exit 0, change nothing"; else fail "no database" "$why"; fi
docker rm -fv "$D1" "$D2" >/dev/null 2>&1

# ================================================================ 2. database as Coolify starts it
POSTGRES_PASSWORD="$PG_PW" APP_DB_PASSWORD="$APP_PW" docker run -d --name "$DB" --network "$NET" \
  --label coolify.type=database \
  -v "$MOUNT:/opt/app-backup" \
  -v "$MOUNT/init-app-role.sh:/docker-entrypoint-initdb.d/10-app-role.sh" \
  -v "$CONF:/etc/postgresql/postgresql.conf" \
  -v "$VOL:/var/lib/postgresql" \
  -e POSTGRES_USER=postgres -e POSTGRES_DB=app -e POSTGRES_PASSWORD -e APP_DB_PASSWORD \
  "$IMG" -c config_file=/etc/postgresql/postgresql.conf >/dev/null || die "cannot start the database container"
if ! wait_for 120 ready_live; then
  docker logs "$DB" 2>&1 | tail -15
  die "database did not become ready"
fi
pass "database starts the way Coolify does (label, mounts, config_file, init script)"

# ---- role rules (database-setup.md)
attrs="$(q "select rolsuper::int::text||rolcreatedb::int::text||rolcreaterole::int::text||rolreplication::int::text||rolbypassrls::int::text||rolcanlogin::int from pg_roles where rolname='app'")"
[[ $attrs == 000001 ]] && pass "role app: NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS, can log in" || fail "role app attributes" "got '$attrs' (want 000001)"
owner="$(q "select pg_get_userbyid(datdba) from pg_database where datname='app'")"
[[ $owner == app ]] && pass "role app owns database app" || fail "role app owns database app" "owner=$owner"
appq() { PGPASSWORD="$APP_PW" docker exec -e PGPASSWORD "$DB" psql -X -h 127.0.0.1 -U app -d app -v ON_ERROR_STOP=1 -Atqc "$1" 2>&1; }
[[ "$(appq 'select current_user')" == app ]] && pass "app logs in with APP_DB_PASSWORD" || fail "app logs in with APP_DB_PASSWORD" "$(appq 'select 1')"
out="$(appq 'create table t(note text)' && appq "insert into t values ('$D0_ROW'), ('$PLAIN')" && appq 'select count(*) from t')"
[[ $out == *2 ]] && pass "app can create tables and write in its database" || fail "app can create tables" "$(snip "$out")"
q "create table noise(x int)" >/dev/null
why=""
appq "copy t to program 'id > /tmp/pwned-$RND'" >/dev/null && why+="COPY TO PROGRAM allowed "
docker exec "$DB" test -e "/tmp/pwned-$RND" && why+="program ran "
appq "select pg_read_file('/etc/passwd')" >/dev/null && why+="pg_read_file allowed "
appq "copy t from '/opt/app-backup/walg.env'" >/dev/null && why+="COPY FROM file allowed "
appq "alter system set archive_mode = off" >/dev/null && why+="ALTER SYSTEM allowed "
appq "set role postgres" >/dev/null && why+="SET ROLE postgres allowed "
[[ "$(q 'show archive_command')" == *archive-wal* ]] || why+="archive_command changed "
[[ -z $why ]] && pass "app cannot COPY PROGRAM / pg_read_file / COPY FROM file / ALTER SYSTEM / SET ROLE postgres" || fail "app is restricted" "$why"

# Missing APP_DB_PASSWORD: the first start must fail.
NOPW="app-backup-test-nopw-$RND"; VOL2="app-backup-test-vol2-$RND"
NAMES+=("$NOPW"); VOLS+=("$VOL2")
POSTGRES_PASSWORD="$PG_PW" docker run -d --name "$NOPW" --network "$NET" \
  -v "$MOUNT:/opt/app-backup" \
  -v "$MOUNT/init-app-role.sh:/docker-entrypoint-initdb.d/10-app-role.sh" \
  -v "$VOL2:/var/lib/postgresql" \
  -e POSTGRES_USER=postgres -e POSTGRES_DB=app -e POSTGRES_PASSWORD "$IMG" >/dev/null
st=""
for _ in $(seq 1 30); do
  st="$(docker inspect -f '{{.State.Status}} {{.State.ExitCode}}' "$NOPW" 2>/dev/null)"
  [[ $st == exited* ]] && break
  sleep 2
done
if [[ $st == exited* && $st != "exited 0" ]]; then pass "missing APP_DB_PASSWORD stops the first start ($st)"; else fail "missing APP_DB_PASSWORD stops the first start" "state: $st"; fi
docker rm -f "$NOPW" >/dev/null 2>&1; docker volume rm -f "$VOL2" >/dev/null 2>&1

# ================================================================ 3. WAL, status without a base
switch_and_wait || fail "setup: first WAL segment archived"
c0="$(store_wals)"
q "insert into noise values (2)" >/dev/null
t0=$SECONDS
# The checkpointer ignores archive_timeout until its first wake-up, 5 minutes after the start: this write may
# take that long, the next one may not.
for _ in $(seq 1 170); do [[ "$(store_wals)" -gt $c0 ]] && break; sleep 2; done
[[ "$(store_wals)" -gt $c0 ]] && pass "first WAL after a start reaches the store within ~5 min ($((SECONDS - t0))s)" || fail "first WAL after a start" "nothing after $((SECONDS - t0))s"
c0="$(store_wals)"
q "insert into noise values (2)" >/dev/null
t0=$SECONDS
for _ in $(seq 1 65); do [[ "$(store_wals)" -gt $c0 ]] && break; sleep 2; done
if [[ "$(store_wals)" -gt $c0 ]]; then pass "WAL reaches the store after a write on its own within ~2 min ($((SECONDS - t0))s)"; else fail "WAL reaches the store after a write" "no new file after $((SECONDS - t0))s"; fi
ID="$(ls "$STORE/pitr" 2>/dev/null | head -1)"
[[ -n $ID && "$(ls "$STORE/pitr" | wc -l)" -eq 1 ]] && pass "one cluster id under store/pitr/ ($ID)" || fail "one cluster id under store/pitr/" "$(ls "$STORE/pitr" 2>&1)"

chk_status "status before any base: fail, reason base or dump, exit 1" 1 fail '^(base|dump)$'

# ================================================================ 4. tick creates base and dump
ab tick
nb="$(store_bases)"; nd="$(store_dumps)"
last="$(tail -n 1 <<<"$OUT")"
why=""
[[ $RC -eq 0 ]] || why+="rc=$RC "
[[ $nb -eq 1 ]] || why+="bases=$nb "
[[ $nd -eq 1 ]] || why+="dumps=$nd "
OUT="$last"; status_format_ok || why+="last line is not a status entry "
[[ "$(sf status)" == ok ]] || why+="status=$(sf status) "
[[ -z $why ]] && pass "tick with nothing yet: creates one base and one dump, ends with an ok status entry" || fail "tick creates base and dump" "$why| $(snip "$(<"$TMP/o") $ERR")"
chk_status "status after tick: ok, exit 0, documented format" 0 ok
[[ "$(sf base_age_h)" == 0 && "$(sf dump_age_h)" == 0 && "$(sf wal_pending)" == 0 ]] && pass "status after tick: base_age_h=0 dump_age_h=0 wal_pending=0" || fail "status fields after tick" "$(snip "$OUT")"
DUMPNAME="$(ls "$STORE/ltr/$ID" 2>/dev/null | head -1)"
[[ $DUMPNAME =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}Z\.dump(\.[a-z0-9]+)?$ ]] && pass "dump stored as store/ltr/<id>/<YYYY-MM-DDTHHMMSSZ>.dump" || fail "dump path format" "ls: $(ls "$STORE/ltr" -R 2>&1 | head -5 | tr '\n' ' ')"

ab list
why=""
[[ $RC -eq 0 ]] || why+="rc=$RC "
grep -qF "$ID" <<<"$OUT" || why+="no cluster id "
grep -qF "${DUMPNAME%.dump}" <<<"$OUT" || why+="dump not listed "
[[ "$(wc -l <<<"$OUT")" -ge 3 ]] || why+="fewer than 3 lines (id, base, dump) "
[[ -z $why ]] && pass "list: cluster id, its base backup and dump" || fail "list" "$why| $(snip "$OUT")"

# Encryption: nothing readable in the store.
if grep -rqF "$PLAIN" "$STORE" 2>/dev/null; then fail "store contents are not plaintext" "marker row found"; else pass "store contents are not plaintext (marker row absent from WAL, base and dump)"; fi
if [[ "$(head -c 5 "$STORE/ltr/$ID/$DUMPNAME")" == PGDMP ]]; then fail "dump file is encrypted" "plain pg_dump header"; else pass "dump file is encrypted (no pg_dump header)"; fi

# ================================================================ 5. restore-dump
fp0="$(live_fp)"
abk restore-dump "$DUMPNAME" --from "$ID"
why=""
[[ $RC -eq 0 ]] || why+="rc=$RC $(snip "$OUT $ERR") "
wait_for 60 ready_restore || why+="restored database not ready "
[[ "$(rq "select count(*) from t where note in ('$D0_ROW', '$PLAIN')")" == 2 ]] || why+="dump data missing "
[[ "$(live_fp)" == "$fp0" ]] || why+="live changed "
leak_check "restore-dump"
[[ -z $why ]] && pass "restore-dump <file> --from <id>: restored database holds the dump's data, live untouched" || fail "restore-dump" "$why"
ab discard
[[ $RC -eq 0 ]] && ! docker ps -a --format '{{.Names}}' | grep -qx "$RESTORE" && ! docker volume ls -q | grep -qx "$RESTORE" && [[ "$(live_fp)" == "$fp0" ]] \
  && pass "discard removes the restored container and volume, live untouched" || fail "discard" "rc=$RC $(snip "$OUT $ERR")"
restore_fails "restore-dump of a file that does not exist: fails fast, nothing left" 60 "$PRIV" restore-dump "1999-01-01T000000Z.dump"
restore_fails "restore --from unknown id: fails fast, nothing left" 60 "$PRIV" restore "$(NOW_UTC)" --from "no-such-cluster-$RND"

# ================================================================ 6. base, dump, tick thresholds
nb0="$(store_bases)"; nd0="$(store_dumps)"
sleep 2
ab base; r1=$RC
ab dump; r2=$RC
[[ $r1 -eq 0 && $r2 -eq 0 && "$(store_bases)" -eq $((nb0 + 1)) && "$(store_dumps)" -eq $((nd0 + 1)) ]] \
  && pass "base and dump each add exactly one copy" || fail "base and dump" "rc=$r1/$r2 bases $nb0->$(store_bases) dumps $nd0->$(store_dumps)"
nb0="$(store_bases)"; nd0="$(store_dumps)"
ab tick
[[ $RC -eq 0 && "$(store_bases)" -eq $nb0 && "$(store_dumps)" -eq $nd0 ]] && pass "tick with fresh base and dump creates nothing" || fail "tick when fresh" "rc=$RC bases $nb0->$(store_bases) dumps $nd0->$(store_dumps)"

age_bases 22
ab tick
[[ $RC -eq 0 && "$(store_bases)" -eq $nb0 && "$(store_dumps)" -eq $nd0 ]] && pass "tick with a 22 h old base creates nothing" || fail "tick with 22 h base" "bases $nb0->$(store_bases)"
age_bases 24
chk_status "status with a 24 h old base is still ok (limit is 26 h)" 0 ok
ab tick
[[ $RC -eq 0 && "$(store_bases)" -eq $((nb0 + 1)) && "$(store_dumps)" -eq $nd0 ]] && pass "tick with a 24 h old base creates a base, no dump" || fail "tick with 24 h base" "rc=$RC bases $nb0->$(store_bases) dumps $nd0->$(store_dumps)"
nb0="$(store_bases)"
age_bases 27
chk_status "status with a 27 h old base: fail, reason base, exit 1" 1 fail '^base$'
ab tick
[[ "$(store_bases)" -eq $((nb0 + 1)) && "$(sf status)" == ok ]] && pass "tick repairs a stale base and ends with status ok" || fail "tick repairs stale base" "bases $nb0->$(store_bases) $(snip "$OUT")"

nd0="$(store_dumps)"; nb0="$(store_bases)"
age_dumps 166
ab tick
[[ "$(store_dumps)" -eq $nd0 && "$(store_bases)" -eq $nb0 ]] && pass "tick with a 166 h old dump creates nothing" || fail "tick with 166 h dump" "dumps $nd0->$(store_dumps)"
age_dumps 180
chk_status "status with a 180 h old dump is still ok (limit is 192 h)" 0 ok
ab tick
[[ "$(store_dumps)" -eq $((nd0 + 1)) && "$(store_bases)" -eq $nb0 ]] && pass "tick with a 180 h old dump creates a dump, no base" || fail "tick with 180 h dump" "dumps $nd0->$(store_dumps)"
nd0="$(store_dumps)"
age_dumps 200
chk_status "status with a 200 h old dump: fail, reason dump, exit 1" 1 fail '^dump$'
ab tick
[[ "$(store_dumps)" -eq $((nd0 + 1)) && "$(sf status)" == ok ]] && pass "tick repairs a stale dump and ends with status ok" || fail "tick repairs stale dump" "dumps $nd0->$(store_dumps)"

# ---- WAL pending, idle database, storage down
find "$STORE/pitr" -path '*wal_005*' -type f -exec touch -d '3 hours ago' {} +
chk_status "idle database with old archived WAL is not an error" 0 ok

find "$STORE" -name wal_005 -exec chown root:root {} + -exec chmod 0755 {} +
q "insert into noise values (3)" >/dev/null; q "select pg_switch_wal()" >/dev/null
for _ in $(seq 1 15); do [[ "$(wal_ready_count)" -ge 1 ]] && break; sleep 2; done
age_wal_pending "10 minutes ago"
ab status
wp="$(sf wal_pending)"; wa="$(sf wal_oldest_pending_s)"
[[ $RC -eq 0 && "$(sf status)" == ok && ${wp:-0} -ge 1 && ${wa:-0} -ge 500 && ${wa:-0} -le 900 ]] \
  && pass "WAL waiting 10 min: status ok, wal_pending>=1, wal_oldest_pending_s about 600" || fail "WAL waiting 10 min" "rc=$RC $(snip "$OUT")"
age_wal_pending "20 minutes ago"
chk_status "WAL waiting 20 min (store not writable): fail, reason wal, exit 1" 1 fail '^wal$'
ab status
[[ "$(sf wal_oldest_pending_s)" -ge 1100 ]] && pass "wal_oldest_pending_s reflects the age (>=1100 s)" || fail "wal_oldest_pending_s" "$(snip "$OUT")"
chown -R 999:999 "$STORE"; chmod -R u+w "$STORE"
catch_up() { ab status; [[ "$(sf wal_pending)" == 0 && $RC -eq 0 ]]; }
if wait_for 180 catch_up; then pass "pending WAL is sent once the store is writable again (wal_pending=0, status ok)"; else fail "pending WAL catches up" "$(snip "$OUT")"; fi

mv "$STORE" "$STORE.away"
chk_status "store gone: fail, reason storage, exit 1" 1 fail '^storage$'
[[ -e $STORE ]] && rm -rf "$STORE"
mv "$STORE.away" "$STORE"
chk_status "store back: status ok again" 0 ok

# ---- more than one database
DUP="app-backup-test-dup-$RND"
NAMES+=("$DUP")
docker run -d --name "$DUP" --label coolify.type=database -v "$MOUNT:/opt/app-backup" --entrypoint sleep "$IMG" infinity >/dev/null 2>&1
ab status
if [[ $RC -ne 0 ]] && ! grep -qF 'no database' <<<"$OUT$ERR" && [[ -n "$OUT$ERR" ]]; then pass "two databases with the label and the mount: error with a message"; else fail "two databases: error" "rc=$RC $(snip "$OUT $ERR")"; fi
ab base
[[ $RC -ne 0 ]] && pass "two databases: base refuses too" || fail "two databases: base refuses" "rc=0"
docker rm -fv "$DUP" >/dev/null 2>&1

# ================================================================ 7. PITR scenario
# Stale passwords in the data at T: promote must still leave the container's variables valid.
docker exec -i "$DB" psql -X -U postgres -d app -v ON_ERROR_STOP=1 -q >/dev/null <<<"alter role app password '$STALE_APP'; alter role postgres password '$STALE_PG';"
q "insert into t values ('$A_ROW')" >/dev/null
sleep 3
T="$(NOW_UTC)"
sleep 3
q "insert into t values ('$B_ROW')" >/dev/null
q "delete from t where note = '$A_ROW'" >/dev/null
sleep 1
switch_and_wait || fail "setup: WAL after T archived"
nb0="$(store_bases)"
ab base   # newer base, taken after T: restore must not use it
[[ $RC -eq 0 && "$(store_bases)" -eq $((nb0 + 1)) ]] || fail "setup: base after T" "rc=$RC"
switch_and_wait || fail "setup: WAL after the newer base archived"
FP_LIVE="$(live_fp)"
[[ "$(q "select count(*) from t where note='$A_ROW'")" == 0 && "$(q "select count(*) from t where note='$B_ROW'")" == 1 ]] || fail "setup: live has A deleted and B present"
BEFORE_STATE="$(state_snap)"

abk restore "$T"
why=""
[[ $RC -eq 0 ]] || why+="rc=$RC $(snip "$OUT $ERR") "
wait_for 90 ready_restore || why+="restored database not ready "
[[ "$(rq "select count(*) from t where note='$A_ROW'")" == 1 ]] || why+="A missing "
[[ "$(rq "select count(*) from t where note='$B_ROW'")" == 0 ]] || why+="B present "
[[ "$(rq "select count(*) from t where note in ('$D0_ROW', '$PLAIN')")" == 2 ]] || why+="older data missing "
leak_check "restore T"
[[ -z $why ]] && pass "PITR to T: A present, B absent (with a newer base taken after T present)" || fail "PITR to T" "$why"
[[ "$(live_fp)" == "$FP_LIVE" ]] && pass "restore leaves the live database untouched (same container run, same data)" || fail "restore leaves live untouched" "$(live_fp) != $FP_LIVE"

pb="$(docker inspect -f '{{json .HostConfig.PortBindings}}' "$RESTORE" 2>&1)"
pp="$(docker port "$RESTORE" 2>&1)"
[[ ( $pb == null || $pb == '{}' ) && -z $pp ]] && pass "restored container publishes no ports" || fail "restored container has no ports" "bindings=$pb port=$pp"

rip="$(ip_of "$RESTORE")"
if [[ -n $rip ]]; then
  netpsql host "$rip" postgres "" "select 1"; a=$NRC
  netpsql host "$rip" postgres "wrong$RND" "select 1"; b=$NRC
  netpsql host "$rip" app "" "select 1"; c=$NRC
  [[ $a -ne 0 && $b -ne 0 && $c -ne 0 ]] && pass "restored database refuses network logins without or with a wrong password" || fail "restored database network auth" "no-pw=$a wrong-pw=$b app-no-pw=$c"
elif [[ "$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$RESTORE")" == none ]]; then
  pass "restored database has no network at all"
else
  fail "restored database network" "no IP, but not network none"
fi

# Restored cluster must not archive: it would be a new timeline in the live cluster's store.
rq "create table z(x int); insert into z values (1); select pg_switch_wal()" >/dev/null
sleep 10
if [[ -z "$(find "$STORE/pitr" -name '0000000[2-9A-F]*' 2>/dev/null | head -1)" ]]; then pass "restored database sends no WAL (no new timeline in the store)"; else fail "restored database sends no WAL" "$(find "$STORE/pitr" -name '0000000[2-9A-F]*' | head -3 | tr '\n' ' ')"; fi

ab status
if [[ $RC -eq 0 ]] && status_format_ok; then pass "status still works while a restored database exists"; else fail "status with a restored database" "rc=$RC $(snip "$OUT $ERR")"; fi

# second restore refused
MID_STATE="$(state_snap)"
why=""
abk restore "$T"; [[ $RC -ne 0 ]] || why+="second restore accepted "
abk restore-dump "$DUMPNAME"; [[ $RC -ne 0 ]] || why+="restore-dump accepted "
[[ "$(state_snap)" == "$MID_STATE" ]] || why+="state changed "
[[ "$(rq "select count(*) from t where note='$A_ROW'")" == 1 ]] || why+="existing restored database damaged "
leak_check "second restore"
[[ -z $why ]] && pass "restore and restore-dump are refused while a restored database exists, which stays intact" || fail "second restore refused" "$why"

ab discard
[[ $RC -eq 0 && "$(state_snap)" == "$BEFORE_STATE" && "$(live_fp)" == "$FP_LIVE" ]] && pass "discard returns to the state before restore, live untouched" || fail "discard after PITR restore" "rc=$RC"

# ================================================================ 8. failures that must be fast and clean
restore_fails "restore: unparseable time" 60 "$PRIV" restore "not a time"
restore_fails "restore: impossible date" 60 "$PRIV" restore "2026-13-45 99:99:99"
restore_fails "restore: time in the future" 60 "$PRIV" restore "$(date -u -d '+1 day' +'%Y-%m-%d %H:%M:%S')"
restore_fails "restore: time before the first base backup" 60 "$PRIV" restore "2000-01-01 00:00:00"
restore_fails "restore: wrong private key" 60 "$PRIV2" restore "$T"
echo "this is not a key" >"$TMP/garbage"
restore_fails "restore: garbage on stdin" 60 "$TMP/garbage" restore "$T"
restore_fails "restore: empty stdin" 60 /dev/null restore "$T"
restore_fails "restore-dump: wrong private key" 60 "$PRIV2" restore-dump "$DUMPNAME"

# Postgres-level failure: target later than the last WAL commit -> recovery cannot reach it.
switch_and_wait
sleep 2
TMISS="$(NOW_UTC)"
restore_fails "restore: failure inside Postgres cleans up" 240 "$PRIV" restore "$TMISS"
if grep -qiE 'recovery ended before|FATAL' <<<"$OUT$ERR"; then pass "restore failure shows the reason from the Postgres log"; else fail "restore failure shows the Postgres log" "$(snip "$OUT $ERR")"; fi

# Interrupted restore: the key must still disappear.
"${ABCMD[@]}" restore "$T" <"$PRIV" >"$TMP/int.out" 2>&1 &
ipid=$!
sleep 8
kill -TERM "$ipid" 2>/dev/null
wait "$ipid" 2>/dev/null
sleep 5
leak_check "interrupted restore"
cat "$TMP/int.out" >>"$TMP/all.out"
# Clean what an interrupted run may leave, so the next steps start from a known state.
ab discard
docker rm -f "$RESTORE" >/dev/null 2>&1
docker volume rm -f "$RESTORE" >/dev/null 2>&1
sleep 2

# ================================================================ 9. restore with explicit zone, then promote
ep="$(date -u -d "$T" +%s)"
TZ_T="$(TZ=Etc/GMT-2 date -d "@$ep" +'%Y-%m-%d %H:%M:%S %:z')"
abk restore "$TZ_T"
if [[ $RC -ne 0 ]]; then
  TZ_T2="$(TZ=Etc/GMT-2 date -d "@$ep" +'%Y-%m-%d %H:%M:%S%z')"
  abk restore "$TZ_T2"
  [[ $RC -eq 0 ]] && TZ_T="$TZ_T2"
fi
why=""
[[ $RC -eq 0 ]] || why+="explicit zone rejected ($TZ_T): $(snip "$OUT $ERR") "
wait_for 90 ready_restore || why+="not ready "
[[ "$(rq "select count(*) from t where note='$A_ROW'")" == 1 && "$(rq "select count(*) from t where note='$B_ROW'")" == 0 ]] || why+="wrong data for time $TZ_T "
leak_check "restore with zone"
[[ -z $why ]] && pass "time with an explicit zone ($TZ_T) means the same moment as T in UTC" || fail "time with explicit zone" "$why"
if [[ -n $why ]]; then   # fall back so that promote is still tested
  ab discard; docker rm -f "$RESTORE" >/dev/null 2>&1; docker volume rm -f "$RESTORE" >/dev/null 2>&1
  abk restore "$T"; wait_for 90 ready_restore
fi

nb0="$(store_bases)"; nw0="$(store_wals)"
VOLS_BEFORE="$(docker volume ls -q | sort)"
START0="$(docker inspect -f '{{.State.StartedAt}}' "$DB")"
ab promote
why=""
[[ $RC -eq 0 ]] || why+="rc=$RC $(snip "$OUT $ERR") "
wait_for 120 ready_live || why+="live not ready after promote "
[[ "$(docker inspect -f '{{.State.Running}}' "$DB" 2>&1)" == true ]] || why+="live container not running "
[[ "$(docker inspect -f '{{.State.StartedAt}}' "$DB")" != "$START0" ]] || why+="live was not restarted "
[[ "$(q "select count(*) from t where note='$A_ROW'")" == 1 && "$(q "select count(*) from t where note='$B_ROW'")" == 0 ]] || why+="live lacks the restored data "
[[ -z $why ]] && pass "promote: live database runs again and holds the restored data (A present, B absent)" || fail "promote" "$why"
leak_check "promote"

attrs="$(q "select rolsuper::int::text||rolcreatedb::int::text||rolcreaterole::int::text||rolreplication::int::text||rolbypassrls::int from pg_roles where rolname='app'")"
[[ $attrs == 00000 ]] && pass "promote: role app still has no privileges" || fail "role app after promote" "$attrs"

why=""
netpsql "$NET" "$DB" app "$APP_PW" "select current_user"; [[ $NRC -eq 0 && $NOUT == app ]] || why+="app original password refused ($(snip "$NOUT")) "
netpsql "$NET" "$DB" postgres "$PG_PW" "select current_user"; [[ $NRC -eq 0 && $NOUT == postgres ]] || why+="postgres original password refused ($(snip "$NOUT")) "
[[ -z $why ]] && pass "promote: network login as app and postgres with the original passwords works (DATABASE_URL stays valid)" || fail "promote: original passwords" "$why"
why=""
netpsql "$NET" "$DB" app "" "select 1"; [[ $NRC -ne 0 ]] || why+="app without password accepted "
netpsql "$NET" "$DB" app "$STALE_APP" "select 1"; [[ $NRC -ne 0 ]] || why+="app with the password stored at T accepted "
netpsql "$NET" "$DB" app "wrong$RND" "select 1"; [[ $NRC -ne 0 ]] || why+="app wrong password accepted "
netpsql "$NET" "$DB" postgres "" "select 1"; [[ $NRC -ne 0 ]] || why+="postgres without password accepted "
netpsql "$NET" "$DB" postgres "$STALE_PG" "select 1"; [[ $NRC -ne 0 ]] || why+="postgres with the password stored at T accepted "
[[ -z $why ]] && pass "promote: network login without or with a wrong password is refused" || fail "promote: wrong passwords" "$why"

newvols="$(comm -13 <(echo "$VOLS_BEFORE") <(docker volume ls -q | sort) | grep -E '^app-backup-before-' | head -1)"
if [[ -n $newvols ]]; then
  pass "promote: old data kept in volume $newvols"
  OLD="app-backup-test-old-$RND"; NAMES+=("$OLD")
  docker run -d --name "$OLD" -v "$newvols:/var/lib/postgresql" -e POSTGRES_PASSWORD="x$RND" "$IMG" >/dev/null 2>&1
  oldq() { [[ "$(docker exec "$OLD" psql -X -U postgres -d app -Atqc "select count(*) from t where note='$B_ROW'" 2>/dev/null)" == 1 ]]; }
  if wait_for 60 oldq; then pass "old volume still holds the pre-promote data (B present)"; else fail "old volume holds the pre-promote data" "$(docker logs "$OLD" 2>&1 | tail -3 | tr '\n' ' ')"; fi
  docker rm -f "$OLD" >/dev/null 2>&1
else
  fail "promote: old data kept in app-backup-before-<time>" "no new volume app-backup-before-*"
fi

# archiving continues and a new base exists
q "insert into t values ('C_$RND')" >/dev/null
if switch_and_wait && [[ "$(store_wals)" -gt $nw0 ]]; then pass "promote: WAL archiving continues after the swap"; else fail "promote: WAL archiving continues" "wals $nw0->$(store_wals)"; fi
if [[ "$(store_bases)" -gt $nb0 ]]; then pass "promote: a new base backup was taken ($nb0 -> $(store_bases))"; else fail "promote: new base backup" "bases $nb0->$(store_bases)"; fi
fresh_status() { ab status; [[ $RC -eq 0 && "$(sf status)" == ok && "$(sf base_age_h)" == 0 ]]; }
if wait_for 120 fresh_status; then pass "promote: status ok with a fresh base afterwards"; else fail "status after promote" "$(snip "$OUT $ERR")"; fi
leak_check "after promote"

# ================================================================ 9b. hostile data in the store
# The VPS key can write to the store, so restored data may come from an attacker.
tl="$(q "select timeline_id from pg_control_checkpoint()")"
if [[ $tl -gt 1 ]] && [[ -n "$(find "$STORE/pitr/$ID" -name "$(printf '%08X' "$tl").history*" 2>/dev/null | head -1)" ]]; then
  pass "promote: the history of the new timeline $tl is in the store"
else
  fail "promote: timeline history in the store" "timeline $tl, $(find "$STORE/pitr/$ID" -name '*.history*' | head -3 | tr '\n' ' ')"
fi

no_key_no_net() { # the restored container: no network, no key, no backup mount
  local m n
  n="$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$RESTORE" 2>&1)"
  m="$(docker inspect -f '{{range .Mounts}}{{.Destination}} {{end}}' "$RESTORE" 2>&1)"
  [[ $n == none && $m != *app-backup-key* && " $m " != *" /opt/app-backup "* ]] || echo "network=$n mounts=$m"
}

# A dump shaped by the app role: a CHECK that escalates whenever the session user is a superuser.
appq "create function hostile_chk(int) returns boolean language plpgsql as \$f\$
begin
  if (select rolsuper from pg_roles where rolname = session_user) then
    execute 'reset role';
    execute \$c\$copy (select 1) to program 'touch /tmp/app-backup-pwned'\$c\$;
  end if;
  return true;
end \$f\$; create table hostile (x int check (hostile_chk(x))); insert into hostile values (1);" >/dev/null
ab dump
HOSTILE_DUMP="$(ls "$STORE/ltr/$ID" | sort | tail -1)"
abk restore-dump "$HOSTILE_DUMP"
why=""
[[ $RC -eq 0 ]] || why+="rc=$RC $(snip "$OUT $ERR") "
wait_for 60 ready_restore || why+="not ready "
docker exec "$RESTORE" test -e /tmp/app-backup-pwned && why+="the dump ran a program as superuser "
[[ "$(rq "select count(*) from hostile")" == 1 ]] || why+="hostile table data missing "
[[ "$(rq "select tableowner from pg_tables where tablename='hostile'")" == app ]] || why+="restored objects not owned by app "
w="$(no_key_no_net)"; [[ -z $w ]] || why+="$w "
leak_check "hostile dump"
[[ -z $why ]] && pass "restore-dump of a dump shaped by the app role: restored as app, no superuser code, no network, no key" || fail "hostile dump" "$why"
ab discard
appq "drop table hostile; drop function hostile_chk(int)" >/dev/null

# A base backup whose configuration loads a library: the restored database must ignore it.
q "alter system set session_preload_libraries = 'app_backup_no_such_library'" >/dev/null
ab base
q "alter system reset session_preload_libraries" >/dev/null
switch_and_wait
abk restore latest
why=""
[[ $RC -eq 0 ]] || why+="rc=$RC $(snip "$OUT $ERR") "
wait_for 90 ready_restore || why+="sessions fail: the library from the restored configuration was loaded "
w="$(no_key_no_net)"; [[ -z $w ]] || why+="$w "
leak_check "hostile base"
[[ -z $why ]] && pass "restore of a base whose configuration preloads a library: ignored, no network, no key" || fail "hostile base" "$why"
ab discard
docker volume ls -q | grep -qx "$RESTORE-work" && fail "discard removes the work volume" "app-backup-restore-work left" || pass "discard removes the work volume too"

# ================================================================ 9c. latest, and a stopped live database
q "insert into t values ('L_$RND')" >/dev/null
switch_and_wait
docker stop -t 60 "$DB" >/dev/null
ab status
why=""
[[ $RC -ne 0 && "$(sf status)" == fail && "$(sf reason)" == db ]] || why+="status with a stopped database: rc=$RC $(snip "$OUT") "
ab list; [[ $RC -eq 0 ]] && grep -qF "$ID" <<<"$OUT" || why+="list with a stopped database: $(snip "$OUT $ERR") "
abk restore latest
[[ $RC -eq 0 ]] || why+="restore latest: rc=$RC $(snip "$OUT $ERR") "
wait_for 90 ready_restore || why+="not ready "
[[ "$(rq "select count(*) from t where note='L_$RND'")" == 1 ]] || why+="the newest archived row is missing "
leak_check "restore latest"
[[ -z $why ]] && pass "with the live database stopped: status says reason=db, list works, restore latest has the newest archived data" || fail "stopped database and restore latest" "$why"
ab discard
docker start "$DB" >/dev/null; wait_for 60 ready_live

# ================================================================ 10. secrets
if ((${#LEAKS[@]} == 0)); then pass "private key leaves no trace after $LEAK_CHECKS command checks (files, tmpfs, docker inspect, volumes, APP_BACKUP_HOME)"; else fail "private key leaves no trace" "$(printf '%s; ' "${LEAKS[@]}")"; fi
sleep 1
kill "$POLLER" 2>/dev/null; POLLER=""
if [[ -s $TMP/ps.hits ]]; then fail "no secret in the process list" "$(wc -l <"$TMP/ps.hits") hits, e.g. $(head -c 120 "$TMP/ps.hits" | sed -E 's/[a-z0-9]{12,}/<redacted>/g')"; else pass "no database password or key material in the process list during the run"; fi
if grep -qF -f "$TMP/secrets.txt" "$TMP/all.out"; then fail "no secret in command output" "a password or key line appears in the output"; else pass "no database password or key material in the output of any command"; fi

echo
echo "SUMMARY: $PASSES passed, $FAILS failed"
[[ $FAILS -eq 0 ]]
