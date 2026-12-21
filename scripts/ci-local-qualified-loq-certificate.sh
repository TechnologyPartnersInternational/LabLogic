#!/usr/bin/env bash
# Sourced by the guarded local edge rehearsal. Only synthetic fixtures are used.
verify_qualified_loq_certificate() {
  test "${CI:-}" = true
  test "${GITHUB_ACTIONS:-}" = true
  [[ "$api" =~ ^http://(127\.0\.0\.1|localhost):[0-9]+$ ]]
  local l=f2510000-0000-4000-8000-000000000001 p=f2510000-0000-4000-8000-000000000008
  local fixture=supabase/tests/below_loq_reporting.test.sql addr=ci-loq-certificate-qa@lablogic.test
  local actor token body retrieval digest
  test "$(head -n 1 "$fixture")" = 'BEGIN;'
  test "$(tail -n 1 "$fixture")" = 'ROLLBACK;'
  test "$(grep -Fxc 'ROLLBACK;' "$fixture")" = 1
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.organizations WHERE id='$l'")" = 0
  { printf 'SET search_path TO public, extensions;\n'; sed '$s/^ROLLBACK;$/COMMIT;/' "$fixture"; } | "${db[@]}" psql "${psql_args[@]}" > "$work/loq-tap.txt"
  awk -f scripts/verify-three-department-tap.awk "$work/loq-tap.txt"
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.projects WHERE id='$p' AND organization_id='$l' AND status='completed'")" = 1
  actor=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$addr" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI LOQ QA"}}')" | jq -er '.user.id // .id')
  [[ "$actor" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  "${db[@]}" psql "${psql_args[@]}" -v actor="$actor" -v lab="$l" <<'SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI LOQ QA'
 WHERE id=:'actor'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'actor'::uuid AND email='ci-loq-certificate-qa@lablogic.test');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT id,'qa_officer',organization_id FROM public.profiles WHERE id=:'actor'::uuid AND organization_id=:'lab'::uuid;
COMMIT;
SQL
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$actor'")" = 1
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$actor' AND organization_id='$l' AND role='qa_officer'")" = 1
  token=$(login "$addr" "$password")
  body=$(jq -nc --arg p "$p" --arg a "$actor" --arg l "$l" '{projectId:$p,includeCalculated:false,confirmAuthorization:true,expectedActor:$a,expectedLab:$l}')
  request "$token" functions/v1/issue-certificate "$body" 200
  retrieval=$(jq -nc --arg p "$p" --arg a "$actor" --arg l "$l" '{_project_id:$p,_expected_actor:$a,_expected_lab:$l,_version:1}')
  request "$token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 200
  jq -er --arg p "$p" --arg l "$l" 'fromjson|select(.project_id==$p and .organization_id==$l and .version==1 and .issuer_name=="CI LOQ QA")|.pdf_base64' "$work/response.json" | base64 --decode > "$work/loq.pdf"
  digest=$(sha256sum "$work/loq.pdf" | cut -d ' ' -f 1)
  jq -e --arg d "$digest" 'fromjson|.pdf_sha256==$d' "$work/response.json" >/dev/null
  pdftotext "$work/loq.pdf" "$work/loq.txt"
  # Assert each value belongs to its own analyte, not merely present somewhere in the PDF.
  awk '
    {gsub(/\f/, ""); sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, "")}
    $0=="Synthetic estimate (SYN-E) - measured" {label="estimate";next}
    $0=="Synthetic conservative (SYN-C) - measured" {label="conservative";next}
    /^Result:/ {if (label=="estimate" && $0=="Result: 0.235 (estimated, below LOQ) mg/L") e++;
      else if (label=="conservative" && $0=="Result: <LOQ mg/L") c++; else bad=1; label=""}
    END {if (bad || e!=1 || c!=1) exit 1}
  ' "$work/loq.txt"
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='$p' AND r.organization_id='$l' AND r.entered_value='0.23456' AND r.canonical_value=0.23456 AND r.qualifier='below_loq' AND r.status='approved'")" = 2
  request "$token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 200
  jq -er --arg d "$digest" 'fromjson|select(.pdf_sha256==$d)|.pdf_base64' "$work/response.json" | base64 --decode > "$work/loq-repeat.pdf"
  cmp "$work/loq.pdf" "$work/loq-repeat.pdf"
  echo 'RES-07: actual issued and retrieved PDF distinguishes a documented below-LOQ estimate from conservative <LOQ, with exact raw readings retained and identical stored bytes.'
}
verify_qualified_loq_certificate
