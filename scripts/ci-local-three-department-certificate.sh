#!/usr/bin/env bash
# Sourced by the existing isolated edge rehearsal. Never runs on a hosted lab.
verify_three_department_certificate() {
  test "${CI:-}" = true
  test "${GITHUB_ACTIONS:-}" = true
  [[ "$api" =~ ^http://(127\.0\.0\.1|localhost):[0-9]+$ ]]
  local pilot_lab=f4700000-0000-4000-8000-000000000001
  local pilot_project=f4700000-0000-4000-8000-000000000005
  local pilot_number=COA-F4700000000040008000000000000005
  local fixture=supabase/tests/three_department_pilot.test.sql
  test "$(head -n 1 "$fixture")" = 'BEGIN;'
  test "$(tail -n 1 "$fixture")" = 'ROLLBACK;'
  test "$(grep -Fxc 'ROLLBACK;' "$fixture")" = 1
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.organizations WHERE id='$pilot_lab'")" = 0
  { printf 'SET search_path TO public, extensions;\n'; sed '$s/^ROLLBACK;$/COMMIT;/' "$fixture"; } | "${db[@]}" psql "${psql_args[@]}" > "$work/pilot-tap.txt"
  if ! awk -f scripts/verify-three-department-tap.awk "$work/pilot-tap.txt"; then
    printf 'Three-department SQL fixture failed or incomplete\n' >&2; return 1
  fi
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.projects WHERE id='$pilot_project' AND organization_id='$pilot_lab' AND status='completed'")" = 1
  local pilot_qa_email=ci-pilot-certificate-qa@lablogic.test
  local pilot_reader_email=ci-pilot-certificate-reader@lablogic.test
  local pilot_qa_id pilot_reader_id pilot_qa_token pilot_reader_token body retrieval digest
  pilot_qa_id=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$pilot_qa_email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI Pilot QA"}}')" | jq -er '.user.id // .id')
  pilot_reader_id=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$pilot_reader_email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI Pilot Reader"}}')" | jq -er '.user.id // .id')
  [[ "$pilot_qa_id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  [[ "$pilot_reader_id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  test "$pilot_qa_id" != "$pilot_reader_id"
  "${db[@]}" psql "${psql_args[@]}" -v q="$pilot_qa_id" -v r="$pilot_reader_id" -v lab="$pilot_lab" <<'SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Pilot QA'
 WHERE id=:'q'::uuid AND organization_id IS NULL AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'q'::uuid AND email='ci-pilot-certificate-qa@lablogic.test');
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Pilot Reader'
 WHERE id=:'r'::uuid AND organization_id IS NULL AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'r'::uuid AND email='ci-pilot-certificate-reader@lablogic.test');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT id,'qa_officer',organization_id FROM public.profiles WHERE id=:'q'::uuid AND organization_id=:'lab'::uuid;
INSERT INTO public.user_roles(user_id,role,organization_id,department_id)
 SELECT id,'lab_supervisor',organization_id,'f4700000-0000-4000-8000-000000000010'::uuid FROM public.profiles WHERE id=:'r'::uuid AND organization_id=:'lab'::uuid;
COMMIT;
SQL
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$pilot_qa_id'")" = 1
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$pilot_reader_id'")" = 1
  pilot_qa_token=$(login "$pilot_qa_email" "$password")
  pilot_reader_token=$(login "$pilot_reader_email" "$password")
  body=$(jq -nc --arg p "$pilot_project" --arg a "$pilot_qa_id" --arg l "$pilot_lab" '{projectId:$p,includeCalculated:false,confirmAuthorization:true,expectedActor:$a,expectedLab:$l}')
  request "$pilot_qa_token" functions/v1/issue-certificate "$body" 200
  jq -e --arg n "$pilot_number" '.number==$n and .version==1' "$work/response.json" >/dev/null
  retrieval=$(jq -nc --arg p "$pilot_project" --arg a "$pilot_qa_id" --arg l "$pilot_lab" '{_project_id:$p,_expected_actor:$a,_expected_lab:$l,_version:1}')
  request "$pilot_qa_token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 200
  jq -er --arg n "$pilot_number" 'fromjson | select(.number==$n and .version==1 and .issuer_name=="CI Pilot QA") | .pdf_base64' "$work/response.json" | base64 --decode > "$work/pilot.pdf"
  digest=$(sha256sum "$work/pilot.pdf" | cut -d ' ' -f 1)
  jq -e --arg d "$digest" 'fromjson | .pdf_sha256==$d' "$work/response.json" >/dev/null
  pdftotext "$work/pilot.pdf" "$work/pilot.txt"
  grep -Fq 'Number of samples: 1' "$work/pilot.txt"
  # Poppler independently extracts the real edge-issued PDF, not a mock.
  grep -Eq '[µμ]g/m³ NO_\(3\)\^\(-\) 7\.50×10¹' "$work/pilot.txt"
  grep -Fq 'Authenticated QA issuance authorization: CI Pilot QA' "$work/pilot.txt"
  local pilot_analysis_date
  pilot_analysis_date=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT analytical_value->>'analysis_date' FROM public.result_approval_snapshots WHERE result_id='f4700000-0000-4000-8000-000000000060'")
  [[ "$pilot_analysis_date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
  awk -v analysis_date="$pilot_analysis_date" -f scripts/verify-three-department-certificate.awk "$work/pilot.txt"
  # A single-department supervisor cannot receive the three-department report.
  retrieval=$(jq --arg a "$pilot_reader_id" '._expected_actor=$a' <<<"$retrieval")
  request "$pilot_reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 403
  # Existing permitted supervisor route: explicit assignments to all three departments, no QA or admin grants.
  "${db[@]}" psql "${psql_args[@]}" -v r="$pilot_reader_id" -v lab="$pilot_lab" <<'SQL' >/dev/null
INSERT INTO public.user_roles(user_id,role,organization_id,department_id)
 SELECT p.id,'lab_supervisor',p.organization_id,d.id FROM public.profiles p CROSS JOIN public.departments d
 WHERE p.id=:'r'::uuid AND p.organization_id=:'lab'::uuid AND d.organization_id=p.organization_id
 AND d.id IN ('f4700000-0000-4000-8000-000000000011','f4700000-0000-4000-8000-000000000012');
SQL
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$pilot_reader_id' AND role='lab_supervisor'")" = 3
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$pilot_reader_id' AND role<>'lab_supervisor'")" = 0
  request "$pilot_reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 200
  jq -er --arg n "$pilot_number" --arg d "$digest" 'fromjson | select(.number==$n and .version==1 and .pdf_sha256==$d) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/pilot-reader.pdf"
  cmp "$work/pilot.pdf" "$work/pilot-reader.pdf"
  request "$pilot_reader_token" functions/v1/issue-certificate "$(jq --arg a "$pilot_reader_id" '.expectedActor=$a' <<<"$body")" 409
  # Bind the actual authenticated other-laboratory identity; a stale actor
  # check alone does not demonstrate tenant isolation.
  local other_id other_lab
  other_id=$(curl "${H[@]}" --fail -H "Authorization: Bearer $admin_token" "$api/auth/v1/user" | jq -er '.id')
  [[ "$other_id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  other_lab=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT organization_id FROM public.profiles WHERE id='$other_id'")
  [[ "$other_lab" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  test "$other_lab" != "$pilot_lab"
  request "$admin_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --arg a "$other_id" --arg l "$other_lab" '._expected_actor=$a | ._expected_lab=$l' <<<"$retrieval")" 403
  request "$admin_token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 403
  # #42: prove the browser-facing archive route under a real administrator-only
  # session, independently of privileged SQL and certificate retrieval rights.
  local pilot_admin_email=ci-pilot-archive-admin@lablogic.test
  local pilot_admin_id pilot_admin_token archive_body
  pilot_admin_id=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$pilot_admin_email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI Pilot Archive Admin"}}')" | jq -er '.user.id // .id')
  [[ "$pilot_admin_id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  test "$pilot_admin_id" != "$pilot_qa_id"
  test "$pilot_admin_id" != "$pilot_reader_id"
  "${db[@]}" psql "${psql_args[@]}" -v a="$pilot_admin_id" -v lab="$pilot_lab" <<'SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Pilot Archive Admin'
 WHERE id=:'a'::uuid AND organization_id IS NULL AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'a'::uuid AND email='ci-pilot-archive-admin@lablogic.test');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT id,'admin',organization_id FROM public.profiles WHERE id=:'a'::uuid AND organization_id=:'lab'::uuid;
COMMIT;
SQL
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$pilot_admin_id'")" = 1
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$pilot_admin_id' AND organization_id='$pilot_lab' AND role='admin'")" = 1
  pilot_admin_token=$(login "$pilot_admin_email" "$password")
  test "$(curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_admin_token" "$api/auth/v1/user" | jq -er '.id')" = "$pilot_admin_id"
  archive_body=$(jq -nc --arg p "$pilot_project" '{_project_id:$p}')
  request "$pilot_qa_token" rest/v1/rpc/export_released_project_records "$archive_body" 403
  request "$pilot_reader_token" rest/v1/rpc/export_released_project_records "$archive_body" 403
  request "$admin_token" rest/v1/rpc/export_released_project_records "$archive_body" 403
  request "$pilot_admin_token" rest/v1/rpc/export_released_project_records "$archive_body" 200
  jq -er 'fromjson' "$work/response.json" > "$work/pilot-project-archive.json"
  jq -e --arg a "$pilot_admin_id" --arg l "$pilot_lab" --arg p "$pilot_project" --arg n "$pilot_number" --arg d "$digest" '
    .archive_type=="released_project_records" and .organization_id==$l and .exported_by==$a and .project.id==$p
    and (.samples|length)==1 and (.results|length)==3 and (.approval_snapshots|length)==3
    and (.issued_certificate|.certificate_number==$n and .version==1 and .pdf_sha256==$d)
    and ([.results[] | {id,canonical_value,is_calculated}]|sort_by(.id))==[
      {id:"f4700000-0000-4000-8000-000000000060",canonical_value:40,is_calculated:false},
      {id:"f4700000-0000-4000-8000-000000000061",canonical_value:0.5,is_calculated:false},
      {id:"f4700000-0000-4000-8000-000000000062",canonical_value:12,is_calculated:false}]
    and ([.audit_events[] | select(.entity_id=="f4700000-0000-4000-8000-000000000060" and .new_value.status=="draft" and (.previous_value.status=="pending_review" or .previous_value.status=="reviewed")) | {reason:.new_value.rejection_reason,value:.previous_value.canonical_value}]|sort_by(.value))==[
      {reason:"Supervisor: check transcription",value:38},{reason:"QA: confirm repeat",value:39}]
  ' "$work/pilot-project-archive.json" >/dev/null
  jq -er '.issued_certificate.pdf_base64' "$work/pilot-project-archive.json" | base64 --decode > "$work/pilot-archive.pdf"
  cmp "$work/pilot.pdf" "$work/pilot-archive.pdf"
  request "$pilot_reader_token" rest/v1/rpc/export_laboratory_records '{}' 403
  request "$pilot_qa_token" rest/v1/rpc/export_laboratory_records '{}' 403
  request "$pilot_admin_token" rest/v1/rpc/export_laboratory_records '{}' 200
  jq -er 'fromjson' "$work/response.json" > "$work/pilot-lab-archive.json"
  jq -e --arg a "$pilot_admin_id" --arg l "$pilot_lab" --slurpfile project "$work/pilot-project-archive.json" '
    . as $lab | $project[0] as $p |
    .archive_type=="laboratory_operational_records" and .organization_id==$l and .exported_by==$a
    and ([.issued_certificates[] | select(.project_id==$p.project.id)]==[$p.issued_certificate])
    and all($p.samples[]; . as $row | any($lab.samples[]; .==$row))
    and all($p.results[]; . as $row | any($lab.results[]; .==$row))
    and all($p.approval_snapshots[]; . as $row | any($lab.approval_snapshots[]; .==$row))
    and all($p.audit_events[]; . as $row | any($lab.audit_events[]; .==$row))
  ' "$work/pilot-lab-archive.json" >/dev/null
  # Exercise every collection through the actual paged archive API and compare
  # it to the same administrator's complete export, before new fixture writes.
  local collection page_limit cursor next page_count collected expected_rows page_body paged
  paged=rest/v1/rpc/export_laboratory_archive_page
  page_body=$(jq -nc --arg a "$pilot_admin_id" --arg l "$pilot_lab" '{_expected_actor:$a,_expected_lab:$l,_collection:"results",_after:null,_limit:2}')
  request "$pilot_qa_token" "$paged" "$(jq --arg a "$pilot_qa_id" '._expected_actor=$a' <<<"$page_body")" 403
  request "$pilot_reader_token" "$paged" "$(jq --arg a "$pilot_reader_id" '._expected_actor=$a' <<<"$page_body")" 403
  request "$pilot_admin_token" "$paged" "$(jq --arg a "$pilot_reader_id" '._expected_actor=$a' <<<"$page_body")" 403
  request "$pilot_admin_token" "$paged" "$(jq --arg l "$other_lab" '._expected_lab=$l' <<<"$page_body")" 403
  request "$pilot_admin_token" "$paged" "$(jq '._collection="auth.users"' <<<"$page_body")" 400
  request "$pilot_admin_token" "$paged" "$(jq '._limit=201' <<<"$page_body")" 400
  request "$admin_token" "$paged" "$(jq --arg a "$other_id" --arg l "$other_lab" '._expected_actor=$a | ._expected_lab=$l | ._collection="organizations"' <<<"$page_body")" 200
  jq -e --arg l "$other_lab" 'fromjson | .organization_id==$l and .total_count==1 and (.records|length)==1 and .records[0].record.id==$l' "$work/response.json" >/dev/null
  for collection in organizations clients projects samples results departments parameters parameter_configs methods test_packages test_package_parameters calculation_rule_configs validation_rule_configs validation_errors compliance_documents user_roles result_calculation_provenance qc_spike_assessments profiles lab_settings approval_snapshots audit_events issued_certificates certificate_amendments; do
    expected_rows="$work/pilot-expected-rows.json"
    jq -e --arg c "$collection" 'if $c=="organizations" then [.organization] else .[$c] end | select(type=="array")' "$work/pilot-lab-archive.json" > "$expected_rows"
    page_limit=100
    case "$collection" in results|approval_snapshots) page_limit=2 ;; issued_certificates|certificate_amendments) page_limit=1 ;; esac
    cursor='null'; page_count=0; collected="$work/pilot-collected.ndjson"
    : > "$collected"
    while :; do
      page_count=$((page_count+1))
      # The full archive's bounded row count supplies a finite traversal limit.
      test "$page_count" -le "$(( $(jq 'length' "$expected_rows") / page_limit + 1 ))"
      page_body=$(jq -nc --arg a "$pilot_admin_id" --arg l "$pilot_lab" --arg c "$collection" --argjson after "$cursor" --argjson n "$page_limit" '{_expected_actor:$a,_expected_lab:$l,_collection:$c,_after:$after,_limit:$n}')
      request "$pilot_admin_token" "$paged" "$page_body" 200
      jq -er 'fromjson' "$work/response.json" > "$work/pilot-page.json"
      jq -e --arg a "$pilot_admin_id" --arg l "$pilot_lab" --arg c "$collection" --argjson after "$cursor" --argjson n "$page_limit" --slurpfile expected "$expected_rows" '
        .schema_version==1 and .archive_type=="laboratory_operational_page" and .organization_id==$l and .exported_by==$a
        and .collection==$c and .after==$after and .page_size==$n and .total_count==($expected[0]|length)
        and (.records|type)=="array" and (.records|length)<=$n
        and all(.records[]; (.key|type)=="string" and (.key|length)>0 and ($after==null or .key>$after) and (.record|type)=="object")
        and ([.records[].key] == ([.records[].key]|sort|unique))
        and (if .has_more==true then (.records|length)==$n and .next_cursor==.records[-1].key
          else .has_more==false and .next_cursor==null end)
      ' "$work/pilot-page.json" >/dev/null
      jq -c '.records[].record' "$work/pilot-page.json" >> "$collected"
      next=$(jq -c '.next_cursor' "$work/pilot-page.json")
      if [ "$next" = null ]; then break; fi
      cursor="$next"
    done
    jq -se --slurpfile expected "$expected_rows" 'sort_by(tojson)==($expected[0]|sort_by(tojson))' "$collected" >/dev/null
  done
  printf 'All 24 paged archive collections match the complete synthetic laboratory export; paging, identity, tenant and role restrictions verified.\n'
  # Source only inside the guarded local pilot function, with its authenticated sessions.
  source scripts/ci-local-pilot-role-sessions.sh
  printf 'Three-department archives: real admin-only session, exact approved values and prior returns, byte-identical issued PDF, complete project evidence in laboratory archive, unauthorized export refusal verified.\n'
  printf 'Three-department synthetic certificate: actual PDF values, methods, approval names, role isolation and byte-identical authorized non-QA retrieval verified. Not staff acceptance or a new report-writer grant.\n'
}
verify_three_department_certificate
