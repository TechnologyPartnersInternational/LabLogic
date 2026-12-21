#!/usr/bin/env bash
# #35 REV-08: actual independent connections against disposable local CI only.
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
INSERT INTO auth.users(id,email) VALUES ('f3510000-0000-4000-8000-000000000002','admin@review-race.test'),('f3510000-0000-4000-8000-000000000003','analyst@review-race.test'),('f3510000-0000-4000-8000-000000000004','supervisor@review-race.test'),('f3510000-0000-4000-8000-000000000005','qa@review-race.test'),('f3510000-0000-4000-8000-000000000006','other@review-race.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3510000-0000-4000-8000-000000000001','Workflow Lab','review-race-lab');
UPDATE public.profiles SET organization_id='f3510000-0000-4000-8000-000000000001' WHERE id IN ('f3510000-0000-4000-8000-000000000002','f3510000-0000-4000-8000-000000000003','f3510000-0000-4000-8000-000000000004','f3510000-0000-4000-8000-000000000005','f3510000-0000-4000-8000-000000000006');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3510000-0000-4000-8000-000000000007','Custom A','custom-a','f3510000-0000-4000-8000-000000000001'),('f3510000-0000-4000-8000-000000000008','Custom B','custom-b','f3510000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3510000-0000-4000-8000-000000000002','admin',NULL,'f3510000-0000-4000-8000-000000000001'),
 ('f3510000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3510000-0000-4000-8000-000000000007','f3510000-0000-4000-8000-000000000001'),
 ('f3510000-0000-4000-8000-000000000004','lab_supervisor','f3510000-0000-4000-8000-000000000007','f3510000-0000-4000-8000-000000000001'),
 ('f3510000-0000-4000-8000-000000000005','qa_officer',NULL,'f3510000-0000-4000-8000-000000000001'),
 ('f3510000-0000-4000-8000-000000000006','wet_chemistry_analyst','f3510000-0000-4000-8000-000000000008','f3510000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3510000-0000-4000-8000-000000000009','Client','f3510000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f3510000-0000-4000-8000-000000000010','WF-1','Workflow','f3510000-0000-4000-8000-000000000009','f3510000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f3510000-0000-4000-8000-000000000011','f3510000-0000-4000-8000-000000000010','WF-S1','water',current_date,'f3510000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3510000-0000-4000-8000-000000000012','WF-M','Method','EPA','f3510000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES ('f3510000-0000-4000-8000-000000000013','Workflow parameter','WF-P','wet_chemistry','Physico-Chemical','f3510000-0000-4000-8000-000000000007','f3510000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES ('f3510000-0000-4000-8000-000000000014','f3510000-0000-4000-8000-000000000013','water','f3510000-0000-4000-8000-000000000012','mg/L',0.1,0.5,'f3510000-0000-4000-8000-000000000001');
UPDATE public.profiles SET full_name='Synthetic Release Officer' WHERE id='f3510000-0000-4000-8000-000000000002';
UPDATE public.profiles SET full_name='Synthetic QA Approver' WHERE id='f3510000-0000-4000-8000-000000000005';
-- #8: second lab administrator and an unrelated department supervisor.
INSERT INTO auth.users(id,email) VALUES ('f3510000-0000-4000-8000-000000000022','external@review-race.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3510000-0000-4000-8000-000000000021','External Lab','review-race-external');
UPDATE public.profiles SET organization_id='f3510000-0000-4000-8000-000000000021' WHERE id='f3510000-0000-4000-8000-000000000022';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f3510000-0000-4000-8000-000000000022','admin','f3510000-0000-4000-8000-000000000021');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES ('f3510000-0000-4000-8000-000000000006','lab_supervisor','f3510000-0000-4000-8000-000000000008','f3510000-0000-4000-8000-000000000001');

-- Independent new fixture: two samples, one waiting result and one editable
-- result. Check the exact snapshot under separated roles.
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f3510000-0000-4000-8000-000000000024','f3510000-0000-4000-8000-000000000010','WF-S2','water',current_date,'f3510000-0000-4000-8000-000000000001');

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000002","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id) VALUES
 ('f3510000-0000-4000-8000-000000000015','f3510000-0000-4000-8000-000000000011','f3510000-0000-4000-8000-000000000014',auth.uid(),public.get_my_org_id()),
 ('f3510000-0000-4000-8000-000000000025','f3510000-0000-4000-8000-000000000024','f3510000-0000-4000-8000-000000000014',auth.uid(),public.get_my_org_id());
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000003","role":"authenticated"}';
UPDATE public.results SET entered_value='1.2',canonical_value=1.2,entered_by=auth.uid() WHERE id IN ('f3510000-0000-4000-8000-000000000015','f3510000-0000-4000-8000-000000000025');
UPDATE public.results SET status='pending_review' WHERE id='f3510000-0000-4000-8000-000000000015';

COMMIT;
SQL
snapshot=$(run_sql <<'SQL'
BEGIN;
CREATE FUNCTION pg_temp.review_snapshot() RETURNS jsonb LANGUAGE sql VOLATILE AS $snap$
 SELECT jsonb_build_object(
  'samples',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'status',s.status,'matrix',s.matrix))
      FROM public.samples s WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'sample_id',r.sample_id,'updated_at',r.updated_at,
      'status',r.status,'entered_value',r.entered_value,'entered_by',r.entered_by,'reviewed_by',r.reviewed_by,'parameter_config_id',r.parameter_config_id))
      FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'evidence',coalesce((SELECT jsonb_agg(to_jsonb(e)) FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010',ARRAY['f3510000-0000-4000-8000-000000000015'::uuid]) e),'[]'::jsonb))
$snap$;
CREATE FUNCTION pg_temp.selected_review_item() RETURNS jsonb LANGUAGE sql VOLATILE AS $item$
 SELECT jsonb_build_array(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at))
 FROM public.results r WHERE r.id='f3510000-0000-4000-8000-000000000015'
$item$;

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT pg_temp.review_snapshot()::text;
ROLLBACK;
SQL
)
test -n "$snapshot"
run_sql >"$work/a.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-review-race-writer';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000003","role":"authenticated"}';
UPDATE public.results SET entered_value='2.4',canonical_value=2.4,draft_edit_reason='Synthetic concurrent correction',draft_edit_number=draft_edit_number+1 WHERE id='f3510000-0000-4000-8000-000000000025' RETURNING id;
SELECT pg_sleep(15);
COMMIT;
SQL
a_pid=$!
sleeping=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-review-race-writer' AND wait_event='PgSleep'")" = 1 ]; then
    sleeping=true; break
  fi
  sleep 0.1
done
if [ "$sleeping" != true ]; then cat "$work/a.log"; exit 1; fi
run_sql -v snapshot="$snapshot" >"$work/b.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-review-race-approver';
SET LOCAL statement_timeout='40s';
CREATE FUNCTION pg_temp.review_snapshot() RETURNS jsonb LANGUAGE sql VOLATILE AS $snap$
 SELECT jsonb_build_object(
  'samples',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'status',s.status,'matrix',s.matrix))
      FROM public.samples s WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'sample_id',r.sample_id,'updated_at',r.updated_at,
      'status',r.status,'entered_value',r.entered_value,'entered_by',r.entered_by,'reviewed_by',r.reviewed_by,'parameter_config_id',r.parameter_config_id))
      FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'evidence',coalesce((SELECT jsonb_agg(to_jsonb(e)) FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010',ARRAY['f3510000-0000-4000-8000-000000000015'::uuid]) e),'[]'::jsonb))
$snap$;
CREATE FUNCTION pg_temp.selected_review_item() RETURNS jsonb LANGUAGE sql VOLATILE AS $item$
 SELECT jsonb_build_array(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at))
 FROM public.results r WHERE r.id='f3510000-0000-4000-8000-000000000015'
$item$;

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),:'snapshot'::jsonb);
COMMIT;
SQL
b_pid=$!
blocked=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity a JOIN pg_stat_activity b ON b.pid=ANY(pg_blocking_pids(a.pid)) WHERE a.application_name='lablogic-review-race-approver' AND b.application_name='lablogic-review-race-writer'")" = 1 ]; then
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
grep -Fxq 'f3510000-0000-4000-8000-000000000025' "$work/a.log"
test "$(run_sql -c "SELECT status FROM public.results WHERE id='f3510000-0000-4000-8000-000000000015'")" = pending_review
test "$(run_sql -c "SELECT entered_value FROM public.results WHERE id='f3510000-0000-4000-8000-000000000025'")" = 2.4
approved=$(run_sql <<'SQL'
BEGIN;
CREATE FUNCTION pg_temp.review_snapshot() RETURNS jsonb LANGUAGE sql VOLATILE AS $snap$
 SELECT jsonb_build_object(
  'samples',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'status',s.status,'matrix',s.matrix))
      FROM public.samples s WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'sample_id',r.sample_id,'updated_at',r.updated_at,
      'status',r.status,'entered_value',r.entered_value,'entered_by',r.entered_by,'reviewed_by',r.reviewed_by,'parameter_config_id',r.parameter_config_id))
      FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'evidence',coalesce((SELECT jsonb_agg(to_jsonb(e)) FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010',ARRAY['f3510000-0000-4000-8000-000000000015'::uuid]) e),'[]'::jsonb))
$snap$;
CREATE FUNCTION pg_temp.selected_review_item() RETURNS jsonb LANGUAGE sql VOLATILE AS $item$
 SELECT jsonb_build_array(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at))
 FROM public.results r WHERE r.id='f3510000-0000-4000-8000-000000000015'
$item$;

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),pg_temp.review_snapshot());
COMMIT;
SQL
)
test "$approved" = 1
test "$(run_sql -c "SELECT status FROM public.results WHERE id='f3510000-0000-4000-8000-000000000015'")" = reviewed
test "$(run_sql -c "SELECT status FROM public.results WHERE id='f3510000-0000-4000-8000-000000000025'")" = draft
echo 'Concurrent project result write and confirmed review: actual lock contention, stale confirmation refused, renewed selective review committed.'

# Same project lock must also bind independently changed recorded flag evidence.
# Use a second QA-only identity; neither QA is the original analyst or reviewer.
run_sql <<'SQL' >/dev/null
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('f3510000-0000-4000-8000-000000000027','qa2@review-race.test');
UPDATE public.profiles SET organization_id='f3510000-0000-4000-8000-000000000001',full_name='Synthetic Independent QA' WHERE id='f3510000-0000-4000-8000-000000000027';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f3510000-0000-4000-8000-000000000027','qa_officer','f3510000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000003","role":"authenticated"}';
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES('f3510000-0000-4000-8000-000000000028','f3510000-0000-4000-8000-000000000015','SYN','Synthetic recorded flag','warning','f3510000-0000-4000-8000-000000000001');
COMMIT;
SQL
snapshot=$(run_sql <<'SQL'
BEGIN;
CREATE FUNCTION pg_temp.review_snapshot() RETURNS jsonb LANGUAGE sql VOLATILE AS $snap$
 SELECT jsonb_build_object(
  'samples',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'status',s.status,'matrix',s.matrix))
      FROM public.samples s WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'sample_id',r.sample_id,'updated_at',r.updated_at,
      'status',r.status,'entered_value',r.entered_value,'entered_by',r.entered_by,'reviewed_by',r.reviewed_by,'parameter_config_id',r.parameter_config_id))
      FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'evidence',coalesce((SELECT jsonb_agg(to_jsonb(e)) FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010',ARRAY['f3510000-0000-4000-8000-000000000015'::uuid]) e),'[]'::jsonb))
$snap$;
CREATE FUNCTION pg_temp.selected_review_item() RETURNS jsonb LANGUAGE sql VOLATILE AS $item$
 SELECT jsonb_build_array(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at))
 FROM public.results r WHERE r.id='f3510000-0000-4000-8000-000000000015'
$item$;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000027","role":"authenticated"}';
SELECT pg_temp.review_snapshot()::text;
ROLLBACK;
SQL
)
test -n "$snapshot"
run_sql >"$work/a.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-evidence-race-writer';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010','f3510000-0000-4000-8000-000000000028',(SELECT updated_at FROM public.results WHERE id='f3510000-0000-4000-8000-000000000015'),'Synthetic independent QA acknowledgement');
SELECT pg_sleep(15);
COMMIT;
SQL
a_pid=$!
sleeping=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-evidence-race-writer' AND wait_event='PgSleep'")" = 1 ]; then sleeping=true; break; fi
  sleep 0.1
done
if [ "$sleeping" != true ]; then cat "$work/a.log"; exit 1; fi
run_sql -v snapshot="$snapshot" >"$work/b.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-evidence-race-approver';
SET LOCAL statement_timeout='40s';
CREATE FUNCTION pg_temp.review_snapshot() RETURNS jsonb LANGUAGE sql VOLATILE AS $snap$
 SELECT jsonb_build_object(
  'samples',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'status',s.status,'matrix',s.matrix))
      FROM public.samples s WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'sample_id',r.sample_id,'updated_at',r.updated_at,
      'status',r.status,'entered_value',r.entered_value,'entered_by',r.entered_by,'reviewed_by',r.reviewed_by,'parameter_config_id',r.parameter_config_id))
      FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'evidence',coalesce((SELECT jsonb_agg(to_jsonb(e)) FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010',ARRAY['f3510000-0000-4000-8000-000000000015'::uuid]) e),'[]'::jsonb))
$snap$;
CREATE FUNCTION pg_temp.selected_review_item() RETURNS jsonb LANGUAGE sql VOLATILE AS $item$
 SELECT jsonb_build_array(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at))
 FROM public.results r WHERE r.id='f3510000-0000-4000-8000-000000000015'
$item$;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000027","role":"authenticated"}';
SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010','reviewed',pg_temp.selected_review_item(),:'snapshot'::jsonb);
COMMIT;
SQL
b_pid=$!
blocked=false
for _ in $(seq 1 60); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity a JOIN pg_stat_activity b ON b.pid=ANY(pg_blocking_pids(a.pid)) WHERE a.application_name='lablogic-evidence-race-approver' AND b.application_name='lablogic-evidence-race-writer'")" = 1 ]; then blocked=true; break; fi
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
grep -Fxq 'f3510000-0000-4000-8000-000000000028' "$work/a.log"
test "$(run_sql -c "SELECT status FROM public.results WHERE id='f3510000-0000-4000-8000-000000000015'")" = reviewed
test "$(run_sql -c "SELECT count(*) FROM public.validation_errors WHERE id='f3510000-0000-4000-8000-000000000028' AND resolved AND resolved_by='f3510000-0000-4000-8000-000000000005'")" = 1
approved=$(run_sql <<'SQL'
BEGIN;
CREATE FUNCTION pg_temp.review_snapshot() RETURNS jsonb LANGUAGE sql VOLATILE AS $snap$
 SELECT jsonb_build_object(
  'samples',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'status',s.status,'matrix',s.matrix))
      FROM public.samples s WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'sample_id',r.sample_id,'updated_at',r.updated_at,
      'status',r.status,'entered_value',r.entered_value,'entered_by',r.entered_by,'reviewed_by',r.reviewed_by,'parameter_config_id',r.parameter_config_id))
      FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3510000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'evidence',coalesce((SELECT jsonb_agg(to_jsonb(e)) FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010',ARRAY['f3510000-0000-4000-8000-000000000015'::uuid]) e),'[]'::jsonb))
$snap$;
CREATE FUNCTION pg_temp.selected_review_item() RETURNS jsonb LANGUAGE sql VOLATILE AS $item$
 SELECT jsonb_build_array(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at))
 FROM public.results r WHERE r.id='f3510000-0000-4000-8000-000000000015'
$item$;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3510000-0000-4000-8000-000000000027","role":"authenticated"}';
SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f3510000-0000-4000-8000-000000000010','reviewed',pg_temp.selected_review_item(),pg_temp.review_snapshot());
COMMIT;
SQL
)
test "$approved" = 1
test "$(run_sql -c "SELECT status FROM public.results WHERE id='f3510000-0000-4000-8000-000000000015'")" = approved
echo 'Concurrent recorded validation acknowledgement and approval: actual lock contention, stale evidence refused, renewed independent QA approval committed.'
