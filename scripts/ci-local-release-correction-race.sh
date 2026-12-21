#!/usr/bin/env bash
# #33/#37/#38: actual competing correction and release of calculated evidence.
# Disposable local CI only. Separate analyst, supervisor, QA and release roles.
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
trap 'rc=$?; printf "Release/correction race failed at line %s (exit %s)\n" "$LINENO" "$rc" >&2; exit "$rc"' ERR
run_sql <<'SQL' >/dev/null
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('f3730000-0000-4000-8000-000000000002','hardness-admin@hardness-race.test'),('f3730000-0000-4000-8000-000000000003','hardness-analyst@hardness-race.test'),('f3730000-0000-4000-8000-000000000004','hardness-supervisor@hardness-race.test'),('f3730000-0000-4000-8000-000000000005','hardness-qa@hardness-race.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3730000-0000-4000-8000-000000000001','Hardness race laboratory','hardness-race-lab');
UPDATE public.profiles SET organization_id='f3730000-0000-4000-8000-000000000001',full_name=CASE id
 WHEN 'f3730000-0000-4000-8000-000000000002' THEN 'Synthetic Release Officer'
 WHEN 'f3730000-0000-4000-8000-000000000003' THEN 'Synthetic Analyst'
 WHEN 'f3730000-0000-4000-8000-000000000004' THEN 'Synthetic Supervisor'
 WHEN 'f3730000-0000-4000-8000-000000000005' THEN 'Synthetic Approving QA'
 END WHERE id IN ('f3730000-0000-4000-8000-000000000002','f3730000-0000-4000-8000-000000000003','f3730000-0000-4000-8000-000000000004','f3730000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3730000-0000-4000-8000-000000000006','Hardness','hardness-synthetic','f3730000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3730000-0000-4000-8000-000000000002','admin',NULL,'f3730000-0000-4000-8000-000000000001'),('f3730000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3730000-0000-4000-8000-000000000006','f3730000-0000-4000-8000-000000000001'),('f3730000-0000-4000-8000-000000000004','lab_supervisor','f3730000-0000-4000-8000-000000000006','f3730000-0000-4000-8000-000000000001'),('f3730000-0000-4000-8000-000000000005','qa_officer',NULL,'f3730000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3730000-0000-4000-8000-000000000007','Synthetic client','f3730000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id,sampler_name,sampler_company) VALUES ('f3730000-0000-4000-8000-000000000008','HARD-01','Synthetic hardness','f3730000-0000-4000-8000-000000000007','f3730000-0000-4000-8000-000000000001','Synthetic Sampler','Synthetic Sampling Co');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id,sample_type,collection_time,container_type,container_count,sample_condition,preservation_type) VALUES ('f3730000-0000-4000-8000-000000000009','f3730000-0000-4000-8000-000000000008','HARD-S1','surface_water',current_date,'f3730000-0000-4000-8000-000000000001','grab','09:15:00',ARRAY['Glass','Plastic'],2,'{"glass":"seal_broken","plastic":"intact"}'::jsonb,'Ice (4 C)');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3730000-0000-4000-8000-000000000010','HARD-M','Synthetic measured method','EPA','f3730000-0000-4000-8000-000000000001'),('f3730000-0000-4000-8000-000000000011','CALC_TH','Fixed hardness calculation','Laboratory','f3730000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f3730000-0000-4000-8000-000000000012','Calcium','Ca','wet_chemistry','Physico-Chemical','f3730000-0000-4000-8000-000000000006','f3730000-0000-4000-8000-000000000001'),('f3730000-0000-4000-8000-000000000013','Magnesium','Mg','wet_chemistry','Physico-Chemical','f3730000-0000-4000-8000-000000000006','f3730000-0000-4000-8000-000000000001'),('f3730000-0000-4000-8000-000000000014','Total Hardness','TH','wet_chemistry','Physico-Chemical','f3730000-0000-4000-8000-000000000006','f3730000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3730000-0000-4000-8000-000000000015','f3730000-0000-4000-8000-000000000012','surface_water','f3730000-0000-4000-8000-000000000010','mg/L',0.1,0.5,1,'f3730000-0000-4000-8000-000000000001'),('f3730000-0000-4000-8000-000000000016','f3730000-0000-4000-8000-000000000013','surface_water','f3730000-0000-4000-8000-000000000010','mg/L',0.1,0.5,1,'f3730000-0000-4000-8000-000000000001'),('f3730000-0000-4000-8000-000000000017','f3730000-0000-4000-8000-000000000014','surface_water','f3730000-0000-4000-8000-000000000011','mg/L as CaCO3',0,0,1,'f3730000-0000-4000-8000-000000000001');
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides) VALUES ('f3730000-0000-4000-8000-000000000001','CALC_TH','Total Hardness','water_quality',true,'{"persist_authorized":1}'::jsonb);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3730000-0000-4000-8000-000000000018','f3730000-0000-4000-8000-000000000009','f3730000-0000-4000-8000-000000000015','f3730000-0000-4000-8000-000000000003','f3730000-0000-4000-8000-000000000001','draft','40',40,'mg/L','mg/L',false),
 ('f3730000-0000-4000-8000-000000000019','f3730000-0000-4000-8000-000000000009','f3730000-0000-4000-8000-000000000016','f3730000-0000-4000-8000-000000000003','f3730000-0000-4000-8000-000000000001','draft','12',12,'mg/L','mg/L',false),
 ('f3730000-0000-4000-8000-000000000020','f3730000-0000-4000-8000-000000000009','f3730000-0000-4000-8000-000000000017','f3730000-0000-4000-8000-000000000002','f3730000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
-- Independently measured hardness uses the same parameter but a separate method/configuration.
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3730000-0000-4000-8000-000000000021','f3730000-0000-4000-8000-000000000014','surface_water','f3730000-0000-4000-8000-000000000010','mg/L as CaCO3',0,0,1,'f3730000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3730000-0000-4000-8000-000000000022','f3730000-0000-4000-8000-000000000009','f3730000-0000-4000-8000-000000000021','f3730000-0000-4000-8000-000000000003','f3730000-0000-4000-8000-000000000001','draft','150',150,'mg/L as CaCO3','mg/L as CaCO3',false);
-- Actual approval transitions; no manufactured approval snapshots.
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000003","role":"authenticated"}';
UPDATE public.results SET status='pending_review' WHERE id IN ('f3730000-0000-4000-8000-000000000018','f3730000-0000-4000-8000-000000000019','f3730000-0000-4000-8000-000000000022');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000004","role":"authenticated"}';
UPDATE public.results SET status='reviewed' WHERE id IN ('f3730000-0000-4000-8000-000000000018','f3730000-0000-4000-8000-000000000019','f3730000-0000-4000-8000-000000000022');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000005","role":"authenticated"}';
UPDATE public.results SET status='approved' WHERE id IN ('f3730000-0000-4000-8000-000000000018','f3730000-0000-4000-8000-000000000019','f3730000-0000-4000-8000-000000000022');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT public.persist_calculation_for_actor(auth.uid(),public.get_my_org_id(),'f3730000-0000-4000-8000-000000000008','f3730000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3730000-0000-4000-8000-000000000020'));
UPDATE public.results SET status='pending_review' WHERE id='f3730000-0000-4000-8000-000000000020';
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000004","role":"authenticated"}';
UPDATE public.results SET status='reviewed' WHERE id='f3730000-0000-4000-8000-000000000020';
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000005","role":"authenticated"}';
UPDATE public.results SET status='approved' WHERE id='f3730000-0000-4000-8000-000000000020';
COMMIT;
SQL
lab=f3730000-0000-4000-8000-000000000001
project=f3730000-0000-4000-8000-000000000008
sample=f3730000-0000-4000-8000-000000000009
calcium=f3730000-0000-4000-8000-000000000018
derived=f3730000-0000-4000-8000-000000000020
measured=f3730000-0000-4000-8000-000000000022
qa=f3730000-0000-4000-8000-000000000005
admin=f3730000-0000-4000-8000-000000000002
evidence_hash() {
  run_sql -c "SELECT md5(coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.result_id,a.approved_at)::text FROM public.result_approval_snapshots a WHERE a.organization_id='$lab'),'[]') || coalesce((SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id)::text FROM public.result_calculation_provenance c WHERE c.organization_id='$lab'),'[]'))"
}
assert_ready() {
  # The calculation provenance predicate intentionally fails closed without
  # an authenticated laboratory identity. Use the real reporting RPC rather
  # than calling its internal evidence helper as the fixture database user.
  local readiness
  readiness=$(run_sql -v actor="$admin" -v lab="$lab" -v project="$project" <<'SQL'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT public.get_project_release_readiness_for_actor(:'actor'::uuid,:'lab'::uuid,:'project'::uuid);
ROLLBACK;
SQL
)
  if ! python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["all_approved"] is True and d["is_ready_for_release"] is True and d["total_results"] == d["approved_results"] == 4 and d["total_samples"] == d["completed_samples"] == 1' <<<"$readiness"; then
    printf 'Authenticated release readiness failed: %s\n' "$readiness" >&2
    return 1
  fi
}
assert_ready
test "$(run_sql -c "SELECT count(*) FROM public.results WHERE id='$derived' AND status='approved' AND canonical_value=149.296 AND calculation_provenance_id IS NOT NULL")" = 1
old_evidence=$(evidence_hash)

# Capture the same pre-action version for the correction in either ordering.
capture_version() {
  IFS='|' read -r revision approval <<<"$(run_sql -F '|' -c "SELECT updated_at,approved_at FROM public.results WHERE id='$calcium' AND status='approved'")"
  test -n "$revision" && test -n "$approval"
}
action() {
  local correction=$1 actor=$2 app=$3 hold=$4
  run_sql -v correction="$correction" -v actor="$actor" -v app="$app" -v hold="$hold" \
    -v lab="$lab" -v project="$project" -v result="$calcium" -v revision="$revision" -v approval="$approval" <<'SQL'
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name=:'app';
SET LOCAL statement_timeout='40s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'actor','role','authenticated')::text,true);
\if :correction
SELECT public.reopen_approval_for_actor(auth.uid(),:'lab'::uuid,:'project'::uuid,:'result'::uuid,:'revision'::timestamptz,:'approval'::timestamptz,'Synthetic calcium correction');
\else
SELECT public.release_project_for_actor(auth.uid(),:'lab'::uuid,:'project'::uuid,'Synthetic concurrent release');
\endif
SELECT pg_sleep(:hold);
COMMIT;
SQL
}
race() {
  local first=$1 first_actor=$2 second=$3 second_actor=$4 error_code=$5
  capture_version
  action "$first" "$first_actor" lablogic-release-correction-winner 15 >"$work/a.log" 2>&1 &
  a_pid=$!
  local sleeping=false blocked=false
  for _ in $(seq 1 60); do
    if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-release-correction-winner' AND wait_event='PgSleep'")" = 1 ]; then sleeping=true; break; fi
    sleep 0.1
  done
  if [ "$sleeping" != true ]; then cat "$work/a.log"; exit 1; fi
  action "$second" "$second_actor" lablogic-release-correction-loser 0 >"$work/b.log" 2>&1 &
  b_pid=$!
  for _ in $(seq 1 60); do
    if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity a JOIN pg_stat_activity b ON b.pid=ANY(pg_blocking_pids(a.pid)) WHERE a.application_name='lablogic-release-correction-loser' AND b.application_name='lablogic-release-correction-winner'")" = 1 ]; then blocked=true; break; fi
    sleep 0.1
  done
  if [ "$blocked" != true ]; then cat "$work/a.log" "$work/b.log"; exit 1; fi
  wait "$a_pid" || { cat "$work/a.log"; exit 1; }
  a_pid=''
  local rc=0
  wait "$b_pid" || rc=$?
  b_pid=''
  test "$rc" -ne 0
  grep -Fq "$error_code" "$work/b.log" || { cat "$work/b.log"; exit 1; }
}
# Correction wins: stale release must observe invalidated calculation and refuse.
race true "$qa" false "$admin" 23514
test "$(run_sql -c "SELECT count(*) FROM public.projects WHERE id='$project' AND status='active' AND released_at IS NULL AND results_issued_date IS NULL AND released_by IS NULL")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.samples WHERE id='$sample' AND status='in_progress'")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.results WHERE id='$calcium' AND status='draft' AND previous_value='40' AND revision_number=1 AND revision_reason='Synthetic calcium correction' AND rejected_by='$qa' AND approved_at IS NULL")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.results WHERE id='$derived' AND status='draft' AND canonical_value IS NULL AND entered_value IS NULL AND calculation_provenance_id IS NULL AND revision_number=1 AND approved_at IS NULL")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.results WHERE id='$measured' AND status='approved' AND canonical_value=150 AND NOT is_calculated")" = 1
test "$(evidence_hash)" = "$old_evidence"
echo 'Correction-first contention: stale release refused, calculated output invalidated, measured hardness and immutable old evidence preserved.'

# Re-enter and reapprove the corrected source, recompute and approve the derived row.
run_sql <<'SQL' >/dev/null
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000003","role":"authenticated"}';
UPDATE public.results SET entered_value='50',canonical_value=50,draft_edit_reason='Synthetic calcium correction',draft_edit_number=draft_edit_number+1 WHERE id='f3730000-0000-4000-8000-000000000018';
UPDATE public.results SET status='pending_review' WHERE id='f3730000-0000-4000-8000-000000000018';
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000004","role":"authenticated"}';
UPDATE public.results SET status='reviewed' WHERE id='f3730000-0000-4000-8000-000000000018';
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000005","role":"authenticated"}';
UPDATE public.results SET status='approved' WHERE id='f3730000-0000-4000-8000-000000000018';
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT public.persist_calculation_for_actor(auth.uid(),public.get_my_org_id(),'f3730000-0000-4000-8000-000000000008','f3730000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3730000-0000-4000-8000-000000000020'));
UPDATE public.results SET status='pending_review' WHERE id='f3730000-0000-4000-8000-000000000020';
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000004","role":"authenticated"}';
UPDATE public.results SET status='reviewed' WHERE id='f3730000-0000-4000-8000-000000000020';
SET LOCAL "request.jwt.claims" TO '{"sub":"f3730000-0000-4000-8000-000000000005","role":"authenticated"}';
UPDATE public.results SET status='approved' WHERE id='f3730000-0000-4000-8000-000000000020';
COMMIT;
SQL
assert_ready
test "$(run_sql -c "SELECT count(*) FROM public.results WHERE id='$derived' AND status='approved' AND canonical_value=174.266 AND calculation_provenance_id IS NOT NULL")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.result_calculation_provenance WHERE result_id='$derived'")" = 2
test "$(run_sql -c "SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='$derived'")" = 2
final_evidence=$(evidence_hash)
test "$old_evidence" != "$final_evidence"
final_results=$(run_sql -c "SELECT md5(jsonb_agg(to_jsonb(r) ORDER BY id)::text) FROM public.results r WHERE sample_id='$sample'")
# Release wins: waiting QA must refuse correction after the release lock commits.
race false "$admin" true "$qa" 42501
test "$(run_sql -c "SELECT count(*) FROM public.projects WHERE id='$project' AND status='completed' AND released_by='$admin' AND released_at IS NOT NULL AND results_issued_date IS NOT NULL AND release_notes='Synthetic concurrent release'")" = 1
test "$(run_sql -c "SELECT count(*) FROM public.samples WHERE id='$sample' AND status='released'")" = 1
test "$(run_sql -c "SELECT md5(jsonb_agg(to_jsonb(r) ORDER BY id)::text) FROM public.results r WHERE sample_id='$sample'")" = "$final_results"
test "$(evidence_hash)" = "$final_evidence"
# Compare decimal values numerically, not by textual scale (174.26600 and
# 174.266 are identical). Require one row per distinct measured/derived result.
certificate_values=$(run_sql <<'SQL'
BEGIN;
SET LOCAL ROLE service_role;
WITH manifest AS (
  SELECT public.certificate_source('f3730000-0000-4000-8000-000000000005','f3730000-0000-4000-8000-000000000008',true)::jsonb AS doc
), entries AS (
  SELECT a FROM manifest CROSS JOIN LATERAL jsonb_array_elements(doc->'results') a
)
SELECT jsonb_build_object(
  'total',count(*),
  'derived_rows',count(*) FILTER (WHERE a->>'result_id'='f3730000-0000-4000-8000-000000000020'),
  'derived_correct',count(*) FILTER (WHERE a->>'result_id'='f3730000-0000-4000-8000-000000000020' AND (a->'analytical_value'->>'canonical_value_text')::numeric=174.266 AND a->'analytical_value'->>'is_calculated'='true'),
  'measured_rows',count(*) FILTER (WHERE a->>'result_id'='f3730000-0000-4000-8000-000000000022'),
  'measured_correct',count(*) FILTER (WHERE a->>'result_id'='f3730000-0000-4000-8000-000000000022' AND (a->'analytical_value'->>'canonical_value_text')::numeric=150 AND a->'analytical_value'->>'is_calculated'='false'),
  'values',jsonb_agg(jsonb_build_object('result_id',a->>'result_id','value',a->'analytical_value'->>'canonical_value_text','calculated',a->'analytical_value'->>'is_calculated') ORDER BY a->>'result_id')
) FROM entries;
ROLLBACK;
SQL
)
printf 'Final certificate manifest values: %s\n' "$certificate_values"
python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["total"]==4 and d["derived_rows"]==1 and d["derived_correct"]==1 and d["measured_rows"]==1 and d["measured_correct"]==1, d' <<< "$certificate_values"
echo 'Release-first contention: late correction refused, actual releaser and note retained, final approved 174.266 certificate source and historical evidence unchanged.'
