#!/usr/bin/env bash
# Test of monitoring.pgboss_stats(), the function app-db-monitor installs, on a real PostgreSQL 18 container.
# The SQL is taken from the script itself (the text between its "begin/end pgboss_stats" marker lines), so the test
# runs exactly what the VPS runs.
#
# Needs root and Docker, so run it on a VPS (offline.sh does not run it):
#   sudo ansible/tests/pgboss-stats.sh
# Optional: PG_IMAGE (default postgres:18.7-trixie, the image of new apps), MONITOR_SCRIPT (path of app-db-monitor).
#
# It only touches one throwaway container named app-pgboss-test-*, removed in a trap.
set -uo pipefail

IMG="${PG_IMAGE:-postgres:18.7-trixie}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="${MONITOR_SCRIPT:-$HERE/../roles/db_monitor/files/app-db-monitor}"

die() { echo "ERROR: $*" >&2; exit 2; }
[[ $EUID -eq 0 ]] || die "run as root"
command -v docker >/dev/null || die "missing tool: docker"
[[ -f $SCRIPT ]] || die "no app-db-monitor script at $SCRIPT"
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null || die "cannot get image $IMG"

FUNC_SQL="$(sed -n '/^-- begin pgboss_stats$/,/^-- end pgboss_stats$/p' "$SCRIPT")"
GRANT_SQL="$(sed -n '/^-- begin pgboss_grants$/,/^-- end pgboss_grants$/p' "$SCRIPT")"
[[ $FUNC_SQL == *"create or replace function monitoring.pgboss_stats"* ]] || die "could not extract the SQL from $SCRIPT"
# The same session options as the script's superuser sessions.
SU_OPTS="$(sed -n "s/^su_opts='\(.*\)'$/\1/p" "$SCRIPT")"
[[ -n $SU_OPTS ]] || die "could not read su_opts from $SCRIPT"

FAILS=0 PASSES=0
pass() { echo "PASS $1"; PASSES=$((PASSES + 1)); }
fail() { echo "FAIL $1${2:+: $2}"; FAILS=$((FAILS + 1)); }
snip() { tr '\n' ' ' <<<"$1" | cut -c1-300; }

DB="app-pgboss-test-$(head -c 200 /dev/urandom | tr -dc 'a-z0-9' | head -c 8)"
cleanup() { docker rm -fv "$DB" >/dev/null 2>&1; }
trap cleanup EXIT
trap 'exit 130' INT TERM

docker run -d --name "$DB" -e POSTGRES_PASSWORD=unused -e POSTGRES_DB=app "$IMG" >/dev/null || die "cannot start the container"
# The init phase listens on the socket only; TCP means the final server is up.
ready=0
for _ in $(seq 1 60); do
  if docker exec "$DB" pg_isready -q -h 127.0.0.1 -U postgres -d app; then ready=1; break; fi
  sleep 1
done
((ready)) || die "database did not start"

# pg USER SQL: run as USER over the local socket (trust), print tuples only, stderr included.
pg() { docker exec "$DB" psql -X -U "$1" -d app -v ON_ERROR_STOP=1 -Atq -F '|' -c "$2" 2>&1; }

# ---------------------------------------------------------------- setup like the real database
# The app owns the database and public; the monitor role is read-only with the search_path app-db-monitor gives it.
pg postgres "create role app login; alter database app owner to app; alter schema public owner to app" >/dev/null
pg postgres "create role monitor login nosuperuser nocreatedb nocreaterole noreplication nobypassrls connection limit 3;
  grant pg_monitor to monitor; alter role monitor set search_path = monitoring, pg_catalog;
  create schema monitoring authorization postgres; grant usage on schema monitoring to monitor" >/dev/null
grants() {
  docker exec -i -u postgres -e PGOPTIONS="$SU_OPTS" "$DB" psql -XAtq -1 -v ON_ERROR_STOP=1 -U postgres -d app <<<"$GRANT_SQL" 2>&1
}
apply() {
  docker exec -i -u postgres -e PGOPTIONS="$SU_OPTS" "$DB" psql -XAtq -1 -v ON_ERROR_STOP=1 -v ver="$1" -U postgres -d app <<<"$FUNC_SQL" 2>&1
}
STATS='select queue, state, jobs, oldest_seconds from monitoring.pgboss_stats() order by 1, 2'

# ---------------------------------------------------------------- 1. function applied before pg-boss exists
out="$(apply v1)"
[[ -z $out ]] && pass "function installs" || fail "function installs" "$(snip "$out")"
out="$(apply v2)"
[[ -z $out ]] && pass "function installs again (create or replace)" || fail "installs again" "$(snip "$out")"
ver="$(pg postgres "select obj_description('monitoring.pgboss_stats()'::regprocedure, 'pg_proc')")"
[[ $ver == v2 ]] && pass "version marker is the comment" || fail "version marker" "$ver"

out="$(pg monitor "$STATS")"
[[ -z $out ]] && pass "no pgboss schema: zero rows, no error" || fail "no pgboss schema" "$(snip "$out")"

# ---------------------------------------------------------------- 2. pg-boss tables (the real columns the function reads)
pg app "
  create schema pgboss;
  create type pgboss.job_state as enum ('created', 'retry', 'active', 'completed', 'cancelled', 'failed');
  create table pgboss.job (
    id uuid not null default gen_random_uuid(),
    name text not null,
    data jsonb,
    state pgboss.job_state not null default 'created',
    start_after timestamptz not null default now(),
    created_on timestamptz not null default now(),
    started_on timestamptz,
    completed_on timestamptz,
    output jsonb,
    primary key (name, id)
  ) partition by list (name);
  create table pgboss.job_q1 partition of pgboss.job for values in ('q1');
  create table pgboss.job_q2 partition of pgboss.job for values in ('q2');
  create table pgboss.job_q3 partition of pgboss.job for values in ('q3');
" >/dev/null || die "cannot create the pgboss tables"
pg app "
  insert into pgboss.job (name, state, created_on, start_after, started_on, completed_on, data, output) values
    -- q1 created and due: ages 100 s and 50 s (oldest 100)
    ('q1', 'created', now() - '100 s'::interval, now() - '100 s'::interval, null, null, '{\"secret\":1}', null),
    ('q1', 'created', now() - '50 s'::interval, now() - '50 s'::interval, null, null, null, null),
    -- q1 created but deferred: not counted
    ('q1', 'created', now() - '10 s'::interval, now() + '1 hour'::interval, null, null, null, null),
    -- q1 retry, due 30 s ago (created long before: the age counts from start_after)
    ('q1', 'retry', now() - '1000 s'::interval, now() - '30 s'::interval, now() - '900 s'::interval, null, null, null),
    -- q1 retry still waiting for its delay: not counted
    ('q1', 'retry', now() - '1000 s'::interval, now() + '5 min'::interval, now() - '900 s'::interval, null, null, null),
    -- q1 active: started 200 s and 20 s ago
    ('q1', 'active', now() - '300 s'::interval, now() - '300 s'::interval, now() - '200 s'::interval, null, null, null),
    ('q1', 'active', now() - '300 s'::interval, now() - '300 s'::interval, now() - '20 s'::interval, null, null, null),
    -- q1 finished: ignored (two failed within the hour, one older)
    ('q1', 'completed', now() - '9000 s'::interval, now() - '9000 s'::interval, now() - '8000 s'::interval, now() - '7000 s'::interval, null, '{\"o\":1}'),
    ('q1', 'completed', now() - '9000 s'::interval, now() - '9000 s'::interval, now() - '8000 s'::interval, now() - '7000 s'::interval, null, null),
    ('q1', 'cancelled', now() - '9000 s'::interval, now() - '9000 s'::interval, null, now() - '7000 s'::interval, null, null),
    ('q1', 'failed', now() - '900 s'::interval, now() - '900 s'::interval, now() - '800 s'::interval, now() - '600 s'::interval, null, null),
    ('q1', 'failed', now() - '900 s'::interval, now() - '900 s'::interval, now() - '800 s'::interval, now() - '60 s'::interval, null, null),
    ('q1', 'failed', now() - '9000 s'::interval, now() - '9000 s'::interval, now() - '8000 s'::interval, now() - '2 hours'::interval, null, null),
    -- q2: one due job, 10 s old
    ('q2', 'created', now() - '10 s'::interval, now() - '10 s'::interval, null, null, null, null),
    -- q3: only finished work and one deferred job: no rows at all
    ('q3', 'completed', now() - '9000 s'::interval, now() - '9000 s'::interval, now() - '8000 s'::interval, now() - '7000 s'::interval, null, null),
    ('q3', 'created', now(), now() + '1 day'::interval, null, null, null, null);
" >/dev/null || die "cannot insert the test jobs"
out="$(pg app "select has_table_privilege('pgboss_stats', 'pgboss.job', 'select')")"
[[ $out == f ]] && pass "before the grant pgboss_stats cannot read pgboss.job" || fail "pgboss_stats reads before the grant" "$out"
out="$(grants)"
[[ -z $out ]] && pass "grants apply" || fail "grants" "$(snip "$out")"

# expect QUEUE STATE JOBS AGE: the row exists with exactly JOBS and an age of AGE to AGE+15 seconds
# (the clock moves while the test runs).
expect() {
  local line j a
  line="$(grep -x "$1|$2|.*" <<<"$OUT")"
  if [[ -z $line ]]; then fail "$LABEL $1 $2" "row missing"; return; fi
  IFS='|' read -r _ _ j a <<<"$line"
  if [[ $j == "$3" && $a -ge $4 && $a -le $(($4 + 15)) ]]; then pass "$LABEL $1 $2 = $3 jobs, oldest $4 s"; else fail "$LABEL $1 $2" "got jobs=$j age=$a"; fi
}
check_stats() { # LABEL
  LABEL=$1
  OUT="$(pg monitor "$STATS")"
  expect q1 created 2 100
  expect q1 retry 1 30
  expect q1 active 2 200
  expect q1 failed_1h 2 0
  expect q2 created 1 10
  local n
  n="$(grep -c . <<<"$OUT")"
  [[ $n == 5 ]] && pass "$LABEL exactly 5 rows (completed, cancelled, old failed, deferred, empty queue ignored)" || fail "$LABEL row count" "$n: $(snip "$OUT")"
  grep -qiE 'secret|"o"' <<<"$OUT" && fail "$LABEL leaks job data" || pass "$LABEL returns no job data"
}
check_stats "with jobs:"

# ---------------------------------------------------------------- 3. privileges
out="$(pg monitor 'select count(*) from pgboss.job')"
grep -q 'permission denied' <<<"$out" && pass "monitor cannot read pgboss.job" || fail "monitor reads pgboss.job" "$(snip "$out")"
out="$(pg app 'select * from monitoring.pgboss_stats()')"
grep -q 'permission denied' <<<"$out" && pass "app cannot call the function" || fail "app calls the function" "$(snip "$out")"
out="$(pg postgres "select has_function_privilege('app', 'monitoring.pgboss_stats()', 'execute'), has_function_privilege('monitor', 'monitoring.pgboss_stats()', 'execute'), (select prosecdef from pg_proc where oid = 'monitoring.pgboss_stats()'::regprocedure), (select proowner::regrole::text from pg_proc where oid = 'monitoring.pgboss_stats()'::regprocedure), (select provolatile from pg_proc where oid = 'monitoring.pgboss_stats()'::regprocedure)")"
[[ $out == 'f|t|t|pgboss_stats|s' ]] && pass "execute only for monitor, security definer, owner pgboss_stats, stable" || fail "function attributes" "$out"
out="$(pg postgres "select rolsuper, rolcanlogin, (select count(*) from pg_auth_members where member = r.oid) from pg_roles r where rolname = 'pgboss_stats'")"
[[ $out == 'f|f|0' ]] && pass "pgboss_stats: no login, no superuser, no memberships" || fail "pgboss_stats role" "$out"
out="$(pg postgres "select count(*) from pg_proc p, unnest(proacl) a where p.oid = 'monitoring.pgboss_stats()'::regprocedure and a::text like '=%'")"
[[ $out == 0 ]] && pass "PUBLIC has no execute" || fail "PUBLIC execute" "$out"

# ---------------------------------------------------------------- 4. search_path tricks by the app role
# The app owns public. Objects shadowing what the function uses must not change anything.
out="$(pg app "
  create function public.now() returns timestamptz language sql as \$\$ select '2000-01-01'::timestamptz \$\$;
  create function public.floor(numeric) returns numeric language sql as \$\$ select 999999::numeric \$\$;
  create function public.to_regclass(text) returns regclass language sql as \$\$ select null::regclass \$\$;
  create function public.count() returns bigint language sql as \$\$ select 777::bigint \$\$;
  create function public.min(timestamptz) returns timestamptz language sql as \$\$ select '2000-01-01'::timestamptz \$\$;
  create function public.extract(text, timestamptz) returns numeric language sql as \$\$ select 5::numeric \$\$;
  create table public.pgboss_job (name text);
  create schema pgboss_x;
")"
[[ -z $out ]] && pass "app created shadowing objects in public" || fail "shadowing objects" "$(snip "$out")"
check_stats "after public shadowing:"
# Also with the app's own search_path settings on every level.
pg postgres "alter role app set search_path = public; alter database app set search_path = public, pgboss" >/dev/null
check_stats "after search_path settings:"

# ---------------------------------------------------------------- 4b. app code inside the function never runs as postgres
# The app owns pgboss: it can put a view calling its own function in place of the table, or a cast on its own type.
# Whatever it runs there must run as pgboss_stats.
pg app "
  create function pgboss.who() returns text language sql volatile as \$\$ select current_user::text \$\$;
  create function pgboss.state_text(pgboss.job_state) returns text language sql volatile as \$\$ select current_user::text \$\$;
  create cast (pgboss.job_state as text) with function pgboss.state_text(pgboss.job_state);
  alter table pgboss.job rename to job_real;
  create view pgboss.job as select pgboss.who() as name, state, start_after, created_on, started_on, completed_on, data, output from pgboss.job_real;
" >/dev/null || die "cannot set up the view and cast"
pg postgres "grant select on pgboss.job to pgboss_stats" >/dev/null
out="$(pg monitor "$STATS")"
users="$(cut -d'|' -f1 <<<"$out" | sort -u | tr '\n' ' ')"
states="$(cut -d'|' -f2 <<<"$out" | sort -u | tr '\n' ' ')"
if [[ -n $out && $users == 'pgboss_stats ' ]] && ! grep -q postgres <<<"$out"; then
  pass "a view in place of pgboss.job runs app code as pgboss_stats (states: $states)"; else
  fail "view or cast runs as another role" "$(snip "$out")"; fi
pg app "
  drop view pgboss.job; alter table pgboss.job_real rename to job;
  drop cast (pgboss.job_state as text); drop function pgboss.state_text(pgboss.job_state); drop function pgboss.who();
" >/dev/null || die "cannot undo the view and cast"

# ---------------------------------------------------------------- 5. re-applying keeps the grants
out="$(apply v3)"
[[ -z $out ]] && pass "re-apply with a new marker" || fail "re-apply" "$(snip "$out")"
check_stats "after re-apply:"

echo
echo "passed: $PASSES, failed: $FAILS"
((FAILS == 0))
