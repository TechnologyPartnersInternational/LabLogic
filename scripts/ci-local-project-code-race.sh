#!/usr/bin/env bash
# #21 PRJ-04: competing authorized project creation with explicit codes.
# No hosted database connection or environment credentials are accepted.
set -euo pipefail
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
BEGIN;
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f2110000-0000-4000-8000-000000000001','Synthetic concurrent project lab','ci-project-race'),
 ('f2110000-0000-4000-8000-000000000002','Synthetic independent project lab','ci-project-race-other');
INSERT INTO auth.users(id,email) VALUES
 ('f2110000-0000-4000-8000-000000000011','ci-project-a@lablogic.test'),
 ('f2110000-0000-4000-8000-000000000012','ci-project-b@lablogic.test'),
 ('f2110000-0000-4000-8000-000000000013','ci-project-other@lablogic.test');
UPDATE public.profiles SET organization_id=CASE WHEN id='f2110000-0000-4000-8000-000000000013' THEN 'f2110000-0000-4000-8000-000000000002'::uuid ELSE 'f2110000-0000-4000-8000-000000000001'::uuid END WHERE id IN ('f2110000-0000-4000-8000-000000000011','f2110000-0000-4000-8000-000000000012','f2110000-0000-4000-8000-000000000013');
INSERT INTO public.user_roles(user_id,role,organization_id) SELECT id,'admin',organization_id FROM public.profiles WHERE id IN ('f2110000-0000-4000-8000-000000000011','f2110000-0000-4000-8000-000000000012','f2110000-0000-4000-8000-000000000013');
INSERT INTO public.clients(id,name,organization_id) VALUES
 ('f2110000-0000-4000-8000-000000000021','Synthetic client A','f2110000-0000-4000-8000-000000000001'),
 ('f2110000-0000-4000-8000-000000000022','Synthetic client B','f2110000-0000-4000-8000-000000000002');
COMMIT;
SQL
# Winner holds an uncommitted code; competitor must actually wait on it.
run_sql >"$work/a.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-ci-project-race-a';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2110000-0000-4000-8000-000000000011","role":"authenticated"}';
INSERT INTO public.projects(id,code,title,client_id,organization_id,created_by) VALUES ('f2110000-0000-4000-8000-000000000031','CI-RACE-001','Original concurrent project','f2110000-0000-4000-8000-000000000021',public.get_my_org_id(),auth.uid()) RETURNING id;
SELECT pg_sleep(15);
COMMIT;
SQL
a_pid=$!
sleeping=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-ci-project-race-a' AND wait_event='PgSleep'")" = 1 ]; then sleeping=true; break; fi
  sleep 0.1
done
if [ "$sleeping" != true ]; then cat "$work/a.log"; exit 1; fi
run_sql >"$work/b.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-ci-project-race-b';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2110000-0000-4000-8000-000000000012","role":"authenticated"}';
INSERT INTO public.projects(id,code,title,client_id,organization_id,created_by) VALUES ('f2110000-0000-4000-8000-000000000032','CI-RACE-001','Competing project','f2110000-0000-4000-8000-000000000021',public.get_my_org_id(),auth.uid()) RETURNING id;
COMMIT;
SQL
b_pid=$!
blocked=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity a JOIN pg_stat_activity b ON b.pid=ANY(pg_blocking_pids(a.pid)) WHERE a.application_name='lablogic-ci-project-race-b' AND b.application_name='lablogic-ci-project-race-a'")" = 1 ]; then blocked=true; break; fi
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
grep -Fq '23505' "$work/b.log" || { cat "$work/b.log"; exit 1; }
grep -Fxq 'f2110000-0000-4000-8000-000000000031' "$work/a.log"
test "$(run_sql -c "SELECT count(*) FROM public.projects WHERE organization_id='f2110000-0000-4000-8000-000000000001' AND code='CI-RACE-001' AND id='f2110000-0000-4000-8000-000000000031' AND title='Original concurrent project' AND created_by='f2110000-0000-4000-8000-000000000011'")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.projects WHERE id='f2110000-0000-4000-8000-000000000032'")" = 0
# The rejected user chooses a distinct explicit code (no numbering policy inferred).
# The same code remains permitted in a different laboratory.
run_sql <<'SQL' >/dev/null
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2110000-0000-4000-8000-000000000012","role":"authenticated"}';
INSERT INTO public.projects(id,code,title,client_id,organization_id,created_by) VALUES ('f2110000-0000-4000-8000-000000000032','CI-RACE-002','Competing project','f2110000-0000-4000-8000-000000000021',public.get_my_org_id(),auth.uid());
COMMIT;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2110000-0000-4000-8000-000000000013","role":"authenticated"}';
INSERT INTO public.projects(id,code,title,client_id,organization_id,created_by) VALUES ('f2110000-0000-4000-8000-000000000033','CI-RACE-001','Independent laboratory project','f2110000-0000-4000-8000-000000000022',public.get_my_org_id(),auth.uid());
COMMIT;
SQL
test "$(run_sql -c "SELECT count(*) FROM public.projects WHERE organization_id='f2110000-0000-4000-8000-000000000001' AND code IN ('CI-RACE-001','CI-RACE-002')")" = 2
test "$(run_sql -c "SELECT count(*) FROM public.projects WHERE organization_id='f2110000-0000-4000-8000-000000000002' AND code='CI-RACE-001'")" = 1
echo 'Concurrent explicit project codes: actual overlap, duplicate refused without overwriting, distinct retry and independent laboratory reuse committed.'

# Automatic allocator must serialize concurrent authorized requests, and both must commit.
run_sql >"$work/a.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-ci-project-auto-a';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2110000-0000-4000-8000-000000000011","role":"authenticated"}';
INSERT INTO public.projects(id,code,title,client_id,organization_id,created_by) VALUES ('f2110000-0000-4000-8000-000000000041','','Automatic concurrent project A','f2110000-0000-4000-8000-000000000021',public.get_my_org_id(),auth.uid()) RETURNING id;
SELECT pg_sleep(8);
COMMIT;
SQL
a_pid=$!
sleeping=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-ci-project-auto-a' AND wait_event='PgSleep'")" = 1 ]; then sleeping=true; break; fi
  sleep 0.1
done
if [ "$sleeping" != true ]; then cat "$work/a.log"; exit 1; fi
run_sql >"$work/b.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-ci-project-auto-b';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2110000-0000-4000-8000-000000000012","role":"authenticated"}';
INSERT INTO public.projects(id,code,title,client_id,organization_id,created_by) VALUES ('f2110000-0000-4000-8000-000000000042','','Automatic concurrent project B','f2110000-0000-4000-8000-000000000021',public.get_my_org_id(),auth.uid()) RETURNING id;
COMMIT;
SQL
b_pid=$!
blocked=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity a JOIN pg_stat_activity b ON b.pid=ANY(pg_blocking_pids(a.pid)) WHERE a.application_name='lablogic-ci-project-auto-b' AND b.application_name='lablogic-ci-project-auto-a'")" = 1 ]; then blocked=true; break; fi
  sleep 0.1
done
if [ "$blocked" != true ]; then cat "$work/a.log" "$work/b.log"; exit 1; fi
wait "$a_pid"
a_pid=''
wait "$b_pid"
b_pid=''
run_sql <<'SQL' >/dev/null
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2110000-0000-4000-8000-000000000013","role":"authenticated"}';
INSERT INTO public.projects(id,code,title,client_id,organization_id,created_by) VALUES ('f2110000-0000-4000-8000-000000000043','','Automatic independent project','f2110000-0000-4000-8000-000000000022',public.get_my_org_id(),auth.uid());
COMMIT;
SQL
test "$(run_sql -c "SELECT count(*) FROM public.projects WHERE organization_id='f2110000-0000-4000-8000-000000000001' AND ((id='f2110000-0000-4000-8000-000000000041' AND code='PRJ-'||extract(year FROM (statement_timestamp() AT TIME ZONE 'UTC'))::integer::text||'-0001') OR (id='f2110000-0000-4000-8000-000000000042' AND code='PRJ-'||extract(year FROM (statement_timestamp() AT TIME ZONE 'UTC'))::integer::text||'-0002'))")" = 2
test "$(run_sql -c "SELECT count(*) FROM public.projects WHERE organization_id='f2110000-0000-4000-8000-000000000002' AND id='f2110000-0000-4000-8000-000000000043' AND code='PRJ-'||extract(year FROM (statement_timestamp() AT TIME ZONE 'UTC'))::integer::text||'-0001'")" = 1
echo 'Concurrent automatic project references: both same-laboratory requests committed distinct sequence values, independent tenant starts at its own sequence.'
