#!/usr/bin/env bash
# #27 RES-10/12: actual competing analyst sessions, atomic draft save and audit.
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
INSERT INTO auth.users(id,email) VALUES ('f2700000-0000-4000-8000-000000000002','admin@draft-race.test'),('f2700000-0000-4000-8000-000000000003','analyst@draft-race.test'),('f2700000-0000-4000-8000-000000000004','supervisor@draft-race.test'),('f2700000-0000-4000-8000-000000000005','qa@draft-race.test'),('f2700000-0000-4000-8000-000000000006','other@draft-race.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f2700000-0000-4000-8000-000000000001','Draft Race Lab','draft-race-lab');
UPDATE public.profiles SET organization_id='f2700000-0000-4000-8000-000000000001' WHERE id IN ('f2700000-0000-4000-8000-000000000002','f2700000-0000-4000-8000-000000000003','f2700000-0000-4000-8000-000000000004','f2700000-0000-4000-8000-000000000005','f2700000-0000-4000-8000-000000000006');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f2700000-0000-4000-8000-000000000007','Custom A','custom-a','f2700000-0000-4000-8000-000000000001'),('f2700000-0000-4000-8000-000000000008','Custom B','custom-b','f2700000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f2700000-0000-4000-8000-000000000002','admin',NULL,'f2700000-0000-4000-8000-000000000001'),
 ('f2700000-0000-4000-8000-000000000003','wet_chemistry_analyst','f2700000-0000-4000-8000-000000000007','f2700000-0000-4000-8000-000000000001'),
 ('f2700000-0000-4000-8000-000000000004','lab_supervisor','f2700000-0000-4000-8000-000000000007','f2700000-0000-4000-8000-000000000001'),
 ('f2700000-0000-4000-8000-000000000004','qa_officer',NULL,'f2700000-0000-4000-8000-000000000001'),
 ('f2700000-0000-4000-8000-000000000005','qa_officer',NULL,'f2700000-0000-4000-8000-000000000001'),
 ('f2700000-0000-4000-8000-000000000006','wet_chemistry_analyst','f2700000-0000-4000-8000-000000000007','f2700000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f2700000-0000-4000-8000-000000000009','Client','f2700000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f2700000-0000-4000-8000-000000000010','WF-1','Workflow','f2700000-0000-4000-8000-000000000009','f2700000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f2700000-0000-4000-8000-000000000011','f2700000-0000-4000-8000-000000000010','WF-S1','water',current_date,'f2700000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f2700000-0000-4000-8000-000000000012','WF-M','Method','EPA','f2700000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES ('f2700000-0000-4000-8000-000000000013','Workflow parameter','WF-P','wet_chemistry','Physico-Chemical','f2700000-0000-4000-8000-000000000007','f2700000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES ('f2700000-0000-4000-8000-000000000014','f2700000-0000-4000-8000-000000000013','water','f2700000-0000-4000-8000-000000000012','mg/L',0.1,0.5,'f2700000-0000-4000-8000-000000000001');

-- #27/#28: two assigned analysts, two real result placeholders, exact original
-- revision and an atomic batch containing an existing but stale second row.
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f2700000-0000-4000-8000-000000000016','f2700000-0000-4000-8000-000000000010','WF-S2','water',current_date,'f2700000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,updated_at)
 VALUES ('f2700000-0000-4000-8000-000000000015','f2700000-0000-4000-8000-000000000011','f2700000-0000-4000-8000-000000000014','f2700000-0000-4000-8000-000000000002','f2700000-0000-4000-8000-000000000001','draft','2000-01-01T00:00:00Z'),
 ('f2700000-0000-4000-8000-000000000017','f2700000-0000-4000-8000-000000000016','f2700000-0000-4000-8000-000000000014','f2700000-0000-4000-8000-000000000002','f2700000-0000-4000-8000-000000000001','draft','2000-01-01T00:00:00Z');
COMMIT;
SQL
# Both analysts independently observe both placeholders before competing.
observed=$(run_sql <<'SQL'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2700000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT count(*) FROM public.results WHERE id IN ('f2700000-0000-4000-8000-000000000015','f2700000-0000-4000-8000-000000000017') AND entered_value IS NULL AND updated_at='2000-01-01T00:00:00Z'::timestamptz;
ROLLBACK;
SQL
)
test "$observed" = 2
observed=$(run_sql <<'SQL'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2700000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT count(*) FROM public.results WHERE id IN ('f2700000-0000-4000-8000-000000000015','f2700000-0000-4000-8000-000000000017') AND entered_value IS NULL AND updated_at='2000-01-01T00:00:00Z'::timestamptz;
ROLLBACK;
SQL
)
test "$observed" = 2
# The winner claims the higher-ID row; the competing batch also includes
# an untouched lower-ID row, which must not partially commit.
run_sql >"$work/a.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-draft-race-writer';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2700000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f2700000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f2700000-0000-4000-8000-000000000017','expectedUpdatedAt','2000-01-01T00:00:00Z','patch',jsonb_build_object('entered_value','25.00','canonical_value',25.00,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false))));
SELECT pg_sleep(15);
COMMIT;
SQL
a_pid=$!
sleeping=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-draft-race-writer' AND wait_event='PgSleep'")" = 1 ]; then
    sleeping=true; break
  fi
  sleep 0.1
done
if [ "$sleeping" != true ]; then cat "$work/a.log"; exit 1; fi
run_sql >"$work/b.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-draft-race-editor';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2700000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f2700000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f2700000-0000-4000-8000-000000000015','expectedUpdatedAt','2000-01-01T00:00:00Z','patch',jsonb_build_object('entered_value','12','canonical_value',12,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false)),
 jsonb_build_object('id','f2700000-0000-4000-8000-000000000017','expectedUpdatedAt','2000-01-01T00:00:00Z','patch',jsonb_build_object('entered_value','99','canonical_value',99,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false))));
COMMIT;
SQL
b_pid=$!
blocked=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity a JOIN pg_stat_activity b ON b.pid=ANY(pg_blocking_pids(a.pid)) WHERE a.application_name='lablogic-draft-race-editor' AND b.application_name='lablogic-draft-race-writer'")" = 1 ]; then
    blocked=true; break
  fi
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
grep -Fq 'PT409' "$work/b.log" || { cat "$work/b.log"; exit 1; }
grep -Fxq '1' "$work/a.log"
test "$(run_sql -c "SELECT count(*) FROM public.results WHERE id='f2700000-0000-4000-8000-000000000017' AND entered_value='25.00' AND canonical_value=25 AND entered_by='f2700000-0000-4000-8000-000000000003' AND updated_at<>'2000-01-01T00:00:00Z'::timestamptz")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.results WHERE id='f2700000-0000-4000-8000-000000000015' AND entered_value IS NULL AND entered_by='f2700000-0000-4000-8000-000000000002' AND updated_at='2000-01-01T00:00:00Z'::timestamptz")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.audit_logs WHERE entity_type='results' AND entity_id IN ('f2700000-0000-4000-8000-000000000015','f2700000-0000-4000-8000-000000000017') AND user_id='f2700000-0000-4000-8000-000000000006'")" = 0
saved=$(run_sql <<'SQL'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2700000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f2700000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f2700000-0000-4000-8000-000000000015','expectedUpdatedAt','2000-01-01T00:00:00Z','patch',jsonb_build_object('entered_value','12','canonical_value',12,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false))));
COMMIT;
SQL
)
test "$saved" = 1
test "$(run_sql -c "SELECT count(*) FROM public.results WHERE id='f2700000-0000-4000-8000-000000000015' AND entered_value='12' AND canonical_value=12 AND entered_by='f2700000-0000-4000-8000-000000000006'")" = 1
echo 'Concurrent draft saves: actual lock contention, stale competing batch refused atomically, original analyst and audit preserved, fresh independent claim committed.'
