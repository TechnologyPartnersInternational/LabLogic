#!/usr/bin/env bash
# #11: deterministic overlapping workspace registrations on a disposable CI database.
set -Eeuo pipefail
set +x
test "${CI:-}" = true
test "${GITHUB_ACTIONS:-}" = true
project_id=$(sed -n 's/^project_id = "\([a-zA-Z0-9_-]*\)"$/\1/p' supabase/config.toml)
test -n "$project_id"
container="supabase_db_$project_id"
test "$(docker inspect --format '{{.State.Running}}' "$container")" = true
db=(docker exec -i "$container" sh -c 'set -eu; export PGPASSWORD="${POSTGRES_PASSWORD:?Local database password unavailable}"; exec "$@"' sh)
psql_args=(-q -X -w -h /var/run/postgresql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -At)
run_sql() { "${db[@]}" psql "${psql_args[@]}" "$@"; }
test "$(run_sql -c "SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory'")" = 1
work=$(mktemp -d)
a_pid=''
b_pid=''
cleanup() {
  if [ -n "$a_pid" ]; then wait "$a_pid" || true; fi
  if [ -n "$b_pid" ]; then wait "$b_pid" || true; fi
  rm -rf "$work"
}
trap cleanup EXIT
run_sql <<'SQL' >/dev/null
INSERT INTO auth.users(id,email) VALUES
 ('b1710000-0000-4000-8000-000000000001','ci-registration-race-a@lablogic.test'),
 ('b1710000-0000-4000-8000-000000000002','ci-registration-race-b@lablogic.test'),
 ('b1710000-0000-4000-8000-000000000003','ci-registration-race-c@lablogic.test');
SQL
# First transaction creates the workspace but deliberately delays commit. The
# second transaction must be observed waiting for that specific transaction.
register_session() {
  local label="$1" actor="$2" slug="$3" pause="$4"
  run_sql -v label="$label" -v actor="$actor" -v slug="$slug" -v pause="$pause" <<'SQL'
\set VERBOSITY verbose
BEGIN;
SELECT set_config('application_name', :'label', true);
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',json_build_object('sub', :'actor','role','authenticated')::text,true);
SELECT public.register_laboratory_workspace(:'actor'::uuid,'Synthetic registration race',:'slug',ARRAY['environmental'],'[{"name":"Wet Chemistry","slug":"wet-chemistry","icon":"beaker","analyte_groups":[{"key":"a","label":"A"}]}]'::jsonb);
SELECT pg_sleep(:'pause'::double precision);
COMMIT;
SQL
}
compete() {
  local a="$1" b="$2" first="$3" second="$4" expected="$5" sleeping=false blocked=false b_status
  register_session lablogic-ci-register-a "$a" "$first" 15 >"$work/a.log" 2>&1 &
  a_pid=$!
  for _ in $(seq 1 60); do
    if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-ci-register-a' AND wait_event='PgSleep'")" = 1 ]; then sleeping=true; break; fi
    sleep 0.1
  done
  if [ "$sleeping" != true ]; then cat "$work/a.log"; exit 1; fi
  register_session lablogic-ci-register-b "$b" "$second" 0 >"$work/b.log" 2>&1 &
  b_pid=$!
  for _ in $(seq 1 60); do
    if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity a JOIN pg_stat_activity b ON b.pid=ANY(pg_blocking_pids(a.pid)) WHERE a.application_name='lablogic-ci-register-b' AND b.application_name='lablogic-ci-register-a'")" = 1 ]; then blocked=true; break; fi
    sleep 0.1
  done
  if [ "$blocked" != true ]; then cat "$work/a.log" "$work/b.log"; exit 1; fi
  wait "$a_pid"
  a_pid=''
  set +e
  wait "$b_pid"
  b_status=$?
  set -e
  b_pid=''
  test "$b_status" -ne 0
  grep -Fq "ERROR:  $expected:" "$work/b.log" || { cat "$work/b.log"; exit 1; }
}
assert_workspace() {
  local actor="$1" slug="$2"
  test "$(run_sql -c "SELECT count(*) FROM public.organizations o JOIN public.profiles p ON p.organization_id=o.id WHERE o.slug='$slug' AND o.created_by='$actor' AND p.id='$actor'")" = 1
  test "$(run_sql -c "SELECT count(*) FROM public.user_roles WHERE user_id='$actor'")" = 1
  test "$(run_sql -c "SELECT count(*) FROM public.user_roles r JOIN public.organizations o ON o.id=r.organization_id WHERE r.user_id='$actor' AND r.role='admin' AND o.slug='$slug'")" = 1
  test "$(run_sql -c "SELECT count(*) FROM public.departments d JOIN public.organizations o ON o.id=d.organization_id WHERE o.slug='$slug' AND d.slug='wet-chemistry'")" = 1
  test "$(run_sql -c "SELECT count(*) FROM public.lab_starter_packs p JOIN public.organizations o ON o.id=p.organization_id WHERE o.slug='$slug' AND p.pack_id='environmental'")" = 1
  test "$(run_sql -c "SELECT (count(*)>0)::int FROM public.lab_matrices m JOIN public.organizations o ON o.id=m.organization_id WHERE o.slug='$slug'")" = 1
}
a=b1710000-0000-4000-8000-000000000001
b=b1710000-0000-4000-8000-000000000002
c=b1710000-0000-4000-8000-000000000003
compete "$a" "$b" ci-register-race-shared ci-register-race-shared 23505
assert_workspace "$a" ci-register-race-shared
test "$(run_sql -c "SELECT count(*) FROM public.profiles WHERE id='$b' AND organization_id IS NULL")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.user_roles WHERE user_id='$b'")" = 0
test "$(run_sql -c "SELECT count(*) FROM public.organizations WHERE created_by='$b'")" = 0
# The losing founder retains their original account and can retry a new slug.
register_session lablogic-ci-register-retry "$b" ci-register-race-retry 0 >/dev/null
assert_workspace "$b" ci-register-race-retry
# Two sessions of the same founder cannot create two separate laboratories.
compete "$c" "$c" ci-register-race-founder ci-register-race-denied 42501
assert_workspace "$c" ci-register-race-founder
test "$(run_sql -c "SELECT count(*) FROM public.organizations WHERE created_by='$c'")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.organizations WHERE slug='ci-register-race-denied'")" = 0
echo 'Concurrent laboratory registration: observed both lock conflicts, duplicate slug rolled back, original account recovered, and one founder cannot create two workspaces.'
