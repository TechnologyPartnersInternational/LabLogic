#!/usr/bin/env bash
# Exercise the real edge function against only the disposable CI stack.
set -Eeuo pipefail
set +x
# Fail closed and report only the line, never expanded shell commands or tokens.
trap 'rc=$?; printf "Local certificate verification failed at line %s (exit %s)\n" "$LINENO" "$rc" >&2; exit "$rc"' ERR
umask 077
test "${CI:-}" = true
test "${GITHUB_ACTIONS:-}" = true
status=$(supabase status -o json)
api=$(jq -er '.API_URL' <<<"$status")
key=$(jq -er '.ANON_KEY // .PUBLISHABLE_KEY' <<<"$status")
[[ "$api" =~ ^http://(127\.0\.0\.1|localhost):[0-9]+$ ]]
test -n "$key"
project_id=$(sed -n 's/^project_id = "\([a-zA-Z0-9_-]*\)"$/\1/p' supabase/config.toml)
test -n "$project_id"
container="supabase_db_$project_id"
test "$(docker inspect --format '{{.State.Running}}' "$container")" = true
db=(docker exec -i "$container" sh -c 'set -eu; export PGPASSWORD="${POSTGRES_PASSWORD:?Local database password unavailable}"; exec "$@"' sh)
psql_args=(-X -w -h /var/run/postgresql -U supabase_admin -v ON_ERROR_STOP=1 -At -d postgres)
project=f3300000-0000-4000-8000-000000000008
lab=f3300000-0000-4000-8000-000000000001
number=COA-F3300000000040008000000000000008
# Require both known fixtures and the absence of an issued certificate.
test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory'")" = 1
test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.projects p JOIN public.organizations o ON o.id=p.organization_id WHERE p.id='$project' AND o.id='$lab' AND o.slug='hardness-synthetic-lab' AND p.status='completed' AND NOT EXISTS (SELECT 1 FROM public.issued_certificates c WHERE c.project_id=p.id)")" = 1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
H=(-sS --max-time 120 -H "apikey: $key" -H 'Content-Type: application/json')
qa_email=ci-certificate-qa@lablogic.test
password=ci-local-only-Certificate-Passw0rd
signup=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$qa_email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI Certificate QA"}}')")
qa_id=$(jq -er '.user.id // .id' <<<"$signup")
[[ "$qa_id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
# Only the newly created synthetic account can receive the fixture QA role.
"${db[@]}" psql "${psql_args[@]}" -v qa_id="$qa_id" -v lab="$lab" <<'SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Certificate QA'
 WHERE id=:'qa_id'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'qa_id'::uuid AND email='ci-certificate-qa@lablogic.test');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT p.id,'qa_officer',p.organization_id FROM public.profiles p JOIN auth.users a ON a.id=p.id
 WHERE p.id=:'qa_id'::uuid AND p.organization_id=:'lab'::uuid AND a.email='ci-certificate-qa@lablogic.test';
COMMIT;
SQL
test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$qa_id' AND organization_id='$lab' AND role='qa_officer'")" = 1
login() {
  curl "${H[@]}" --fail "$api/auth/v1/token?grant_type=password" --data "$(jq -nc --arg e "$1" --arg p "$2" '{email:$e,password:$p}')" | jq -er '.access_token'
}
qa_token=$(login "$qa_email" "$password")
admin_token=$(login "$TEST_EMAIL" "$TEST_PASSWORD")
request() {
  local token=$1 path=$2 body=$3 expected=$4 got
  got=$(curl "${H[@]}" -H "Authorization: Bearer $token" --output "$work/response.json" --write-out '%{http_code}' "$api/$path" --data "$body")
  if [ "$got" != "$expected" ]; then printf 'Local certificate endpoint: expected HTTP %s, got %s\n' "$expected" "$got" >&2; return 1; fi
}
get_body=$(jq -nc --arg p "$project" '{_project_id:$p}')
issue_body=$(jq -nc --arg p "$project" --arg a "$qa_id" --arg l "$lab" '{projectId:$p,includeCalculated:true,confirmAuthorization:true,expectedActor:$a,expectedLab:$l}')
request "$qa_token" functions/v1/issue-certificate "$(jq '.expectedActor="f3300000-0000-4000-8000-000000000002"' <<<"$issue_body")" 409
request "$qa_token" functions/v1/issue-certificate "$(jq '.expectedLab="f3300000-0000-4000-8000-000000000099"' <<<"$issue_body")" 409
request "$qa_token" rest/v1/rpc/get_issued_certificate "$get_body" 200
jq -e '. == null' "$work/response.json" >/dev/null
request "$admin_token" functions/v1/issue-certificate "$issue_body" 409
request "$qa_token" functions/v1/issue-certificate "$(jq '.confirmAuthorization=false' <<<"$issue_body")" 400
request "$qa_token" functions/v1/issue-certificate "$issue_body" 200
jq -e --arg number "$number" '.number==$number' "$work/response.json" >/dev/null
retrieve() {
  request "$qa_token" rest/v1/rpc/get_issued_certificate "$get_body" 200
  jq -er 'fromjson | select(.number=="COA-F3300000000040008000000000000008" and .version==1 and .issuer_name=="CI Certificate QA") | .pdf_base64' "$work/response.json" | base64 --decode > "$1"
}
retrieve "$work/first.pdf"
pdftotext "$work/first.pdf" "$work/text.txt"
grep -Fq 'Authenticated QA issuance authorization: CI Certificate QA' "$work/text.txt"
grep -Fq 'Number of samples: 1' "$work/text.txt"
grep -Fq 'Sampled by: Synthetic Sampler | Company: Synthetic Sampling Co' "$work/text.txt"
grep -Fq 'Sampling type: grab | Time: 09:15:00' "$work/text.txt"
grep -Fq 'Containers: Glass, Plastic | Count: 2' "$work/text.txt"
grep -Fq 'Result: 174.3 mg/L as CaCO3' "$work/text.txt"
grep -Fq 'Result: 150 mg/L as CaCO3' "$work/text.txt"
grep -Fiq 'Total Hardness (TH) - calculated' "$work/text.txt"
grep -Fiq 'Total Hardness (TH) - measured' "$work/text.txt"
if grep -Fq '149.3 mg/L as CaCO3' "$work/text.txt"; then exit 1; fi
request "$qa_token" functions/v1/issue-certificate "$issue_body" 409
retrieve "$work/second.pdf"
cmp "$work/first.pdf" "$work/second.pdf"
# CFG-14: exercise a legitimate future method/limit revision after actual issuance.
# The fixture's assigned configuration is protected; create a distinct revision
# without bypassing its integrity triggers. This entire database is disposable CI.
"${db[@]}" psql "${psql_args[@]}" <<'SQL' > "$work/metadata-revision.txt"
BEGIN;
DO $test$
BEGIN
 BEGIN
  UPDATE public.parameter_configs SET mdl=0.2 WHERE id='f3300000-0000-4000-8000-000000000015';
  RAISE EXCEPTION 'Historical configuration unexpectedly changed';
 EXCEPTION WHEN SQLSTATE '23514' THEN NULL;
 END;
END;
$test$;
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000098','HARD-M-CI-V2','Synthetic future method','EPA','f3300000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000099','f3300000-0000-4000-8000-000000000012','surface_water','f3300000-0000-4000-8000-000000000098','mg/L',0.2,0.8,1,'f3300000-0000-4000-8000-000000000001');
COMMIT;
SELECT count(*)=1 FROM public.parameter_configs
 WHERE id='f3300000-0000-4000-8000-000000000015' AND mdl=0.1 AND loq=0.5
 AND method_id='f3300000-0000-4000-8000-000000000010';
SELECT count(*)=1 FROM public.parameter_configs
 WHERE id='f3300000-0000-4000-8000-000000000099' AND mdl=0.2 AND loq=0.8
 AND method_id='f3300000-0000-4000-8000-000000000098';
SQL
test "$(grep -Fxc 't' "$work/metadata-revision.txt")" = 2
retrieve "$work/after-revision.pdf"
cmp "$work/first.pdf" "$work/after-revision.pdf"
# PostgreSQL DECIMAL(12,6) retains trailing zeros in the frozen metadata.
# Match the exact numeric limits and complete original method code, not one
# particular decimal rendering; do not accept a changed method or limit.
original_limits='^[[:space:]]*MDL: 0\.10* \| LOQ: 0\.50* \| Method: HARD-M[[:space:]]*$'
grep -Eq "$original_limits" "$work/text.txt"
request "$admin_token" rest/v1/rpc/get_issued_certificate "$get_body" 403
echo 'Local edge issuance: actual QA authentication, corrected and measured hardness, duplicate refusal, exact original retrieval and cross-laboratory denial verified.'

# Real scope amendment; no changes to released analytical data.
version_body=$(jq -nc --arg p "$project" '{_project_id:$p,_version:null}')
amend_body=$(jq '. + {includeCalculated:false,expectedVersion:1,amendmentReason:"Correct reporting scope"}' <<<"$issue_body")
request "$admin_token" functions/v1/issue-certificate "$amend_body" 409
request "$qa_token" functions/v1/issue-certificate "$(jq '.amendmentReason=""' <<<"$amend_body")" 400
request "$qa_token" functions/v1/issue-certificate "$(jq '.includeCalculated=true' <<<"$amend_body")" 409
request "$qa_token" functions/v1/issue-certificate "$amend_body" 200
jq -e --arg number "$number" '.number==$number and .version==2' "$work/response.json" >/dev/null
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$version_body" 200
jq -er 'fromjson | select(.version==2 and .include_calculated==false) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/amended.pdf"
pdftotext "$work/amended.pdf" "$work/amended.txt"
grep -Fq 'AMENDED CERTIFICATE - supersedes version 1' "$work/amended.txt"
grep -Fq 'Correct reporting scope' "$work/amended.txt"
grep -Fq 'Sampled by: Synthetic Sampler | Company: Synthetic Sampling Co' "$work/amended.txt"
grep -Fq 'Containers: Glass, Plastic | Count: 2' "$work/amended.txt"
grep -Fq 'Result: 150 mg/L as CaCO3' "$work/amended.txt"
grep -Eq "$original_limits" "$work/amended.txt"
if grep -Fq 'HARD-M-CI-V2' "$work/amended.txt"; then exit 1; fi
if grep -Fq '174.3 mg/L as CaCO3' "$work/amended.txt" || grep -Fq '149.3 mg/L as CaCO3' "$work/amended.txt"; then exit 1; fi
request "$qa_token" functions/v1/issue-certificate "$amend_body" 409
request "$admin_token" rest/v1/rpc/get_issued_certificate_version "$version_body" 403
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$(jq '._version=1' <<<"$version_body")" 200
jq -er 'fromjson | select(.version==1 and .include_calculated==true) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/old.pdf"
cmp "$work/first.pdf" "$work/old.pdf"
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$(jq '._version=2' <<<"$version_body")" 200
jq -er 'fromjson | select(.version==2) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/amended-again.pdf"
cmp "$work/amended.pdf" "$work/amended-again.pdf"
echo 'Local scope amendment: reasoned QA authorization, prior version reference, stale/no-op refusal, cross-lab denial, measured-only PDF and byte-identical prior/current retrieval verified.'

# Reinclude the approved calculated value in a further authorized version.
# This must not resurrect the superseded 149.3 result or replace either PDF.
third_body=$(jq '. + {includeCalculated:true,expectedVersion:2,amendmentReason:"Restore approved calculated scope"}' <<<"$issue_body")
request "$qa_token" functions/v1/issue-certificate "$third_body" 200
jq -e --arg number "$number" '.number==$number and .version==3' "$work/response.json" >/dev/null
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$version_body" 200
jq -er 'fromjson | select(.version==3 and .include_calculated==true) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/third.pdf"
pdftotext "$work/third.pdf" "$work/third.txt"
grep -Fq 'AMENDED CERTIFICATE - supersedes version 2' "$work/third.txt"
grep -Fq 'Result: 174.3 mg/L as CaCO3' "$work/third.txt"
grep -Fq 'Result: 150 mg/L as CaCO3' "$work/third.txt"
grep -Eq "$original_limits" "$work/third.txt"
if grep -Fq 'HARD-M-CI-V2' "$work/third.txt"; then exit 1; fi
if grep -Fq '149.3 mg/L as CaCO3' "$work/third.txt"; then exit 1; fi
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$(jq '._version=2' <<<"$version_body")" 200
jq -er 'fromjson | select(.version==2) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/second-after-third.pdf"
cmp "$work/amended.pdf" "$work/second-after-third.pdf"
retrieve "$work/original-after-third.pdf"
cmp "$work/first.pdf" "$work/original-after-third.pdf"
# Check archives using the synthetic fixture's original administrator context
# inside the ephemeral local database (never a hosted SQL connection).
"${db[@]}" psql "${psql_args[@]}" <<'SQL' > "$work/archive-check.txt"
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
WITH project_archive AS (
 SELECT public.export_released_project_records('f3300000-0000-4000-8000-000000000008')::jsonb a
), lab_archive AS (SELECT public.export_laboratory_records()::jsonb a)
SELECT (jsonb_array_length(p.a->'certificate_amendments')=2
 AND jsonb_array_length(l.a->'certificate_amendments')=2
 AND p.a->'certificate_amendments'=l.a->'certificate_amendments'
 -- Both export routes must preserve the synthetic corrected analytical history,
 -- not merely the PDF bytes. Compare complete JSONB rows (no floating-point conversion).
 AND (l.a->'samples') @> (p.a->'samples')
 AND (l.a->'results') @> (p.a->'results')
 AND (l.a->'approval_snapshots') @> (p.a->'approval_snapshots')
 AND (l.a->'result_calculation_provenance') @> (p.a->'calculation_provenance')
 AND jsonb_array_length(p.a->'samples')=1
 AND jsonb_array_length(p.a->'results')=4
 AND jsonb_array_length(p.a->'approval_snapshots')=6
 AND jsonb_array_length(p.a->'calculation_provenance')=2
 AND EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.a->'results') r
   WHERE r->>'id'='f3300000-0000-4000-8000-000000000020'
     AND r->'canonical_value'='174.3'::jsonb AND r->'is_calculated'='true'::jsonb
     AND EXISTS (SELECT 1 FROM jsonb_array_elements(p.a->'calculation_provenance') q
       WHERE q->>'id'=r->>'calculation_provenance_id' AND q->>'result_id'=r->>'id'
         AND q->'output_value'='174.3'::jsonb)
 )
 AND EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.a->'approval_snapshots') a
   WHERE a->>'result_id'='f3300000-0000-4000-8000-000000000020'
     AND a->'analytical_value'->'canonical_value'='149.3'::jsonb
 )
 AND EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.a->'calculation_provenance') q
   WHERE q->'output_value'='149.3'::jsonb
 )
 AND NOT EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.a->'calculation_provenance') q
   CROSS JOIN LATERAL jsonb_array_elements(q->'input_snapshots') i
   WHERE NOT EXISTS (
     SELECT 1 FROM jsonb_array_elements(p.a->'approval_snapshots') a
     WHERE a->>'result_id'=i->>'result_id'
       AND (a->>'approved_at')::timestamptz=(i->>'approved_at')::timestamptz
       AND a->>'approved_by'=i->>'approved_by'
       AND a->>'sample_id'=q->>'sample_id'
       AND a->'metadata'=i->'metadata'
       AND a->'analytical_value'=i->'analytical_value'
       AND a->'analytical_value'->'is_calculated'='false'::jsonb
   )
 )
 AND (l.a->'issued_certificates') @> jsonb_build_array(p.a->'issued_certificate')
 AND p.a->'issued_certificate'->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',1)::jsonb->>'pdf_base64'
 AND p.a->'certificate_amendments'->0->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)::jsonb->>'pdf_base64'
 AND p.a->'certificate_amendments'->1->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',3)::jsonb->>'pdf_base64')::text
FROM project_archive p CROSS JOIN lab_archive l;
ROLLBACK;
SQL
grep -Fxq 'true' "$work/archive-check.txt"
echo 'Local version chain: corrected hardness restored in version 3, earlier versions immutable, project and laboratory archives retain actual amended PDFs.'

# Capacity test: store two synthetic padded artifacts through the same authorized
# server RPC, solely in a transaction that is rolled back before the restore.
# The padded bytes exercise size handling, not PDF rendering or client delivery.
"${db[@]}" psql "${psql_args[@]}" -v qa_id="$qa_id" <<'SQL' > "$work/oversize-check.txt"
BEGIN;
SET LOCAL ROLE service_role;
SELECT public.store_certificate_amendment(:'qa_id'::uuid,
 'f3300000-0000-4000-8000-000000000008',false,3,'Synthetic archive capacity test',
 public.certificate_amendment_source(:'qa_id'::uuid,'f3300000-0000-4000-8000-000000000008',false,3,'Synthetic archive capacity test'),
 encode(convert_to('%PDF-'||repeat('0',8000000),'UTF8'),'base64'));
SELECT public.store_certificate_amendment(:'qa_id'::uuid,
 'f3300000-0000-4000-8000-000000000008',true,4,'Synthetic archive capacity test',
 public.certificate_amendment_source(:'qa_id'::uuid,'f3300000-0000-4000-8000-000000000008',true,4,'Synthetic archive capacity test'),
 encode(convert_to('%PDF-'||repeat('0',8000000),'UTF8'),'base64'));
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
DO $test$
BEGIN
 BEGIN
  PERFORM public.export_released_project_records('f3300000-0000-4000-8000-000000000008');
  RAISE EXCEPTION 'Oversized project archive unexpectedly succeeded';
 EXCEPTION WHEN SQLSTATE '54000' THEN NULL;
 END;
 BEGIN
  PERFORM public.export_laboratory_records();
  RAISE EXCEPTION 'Oversized laboratory archive unexpectedly succeeded';
 EXCEPTION WHEN SQLSTATE '54000' THEN NULL;
 END;
END;
$test$;
ROLLBACK;
SELECT count(*)=2 FROM public.issued_certificate_amendments WHERE project_id='f3300000-0000-4000-8000-000000000008';
SQL
grep -Fxq 't' "$work/oversize-check.txt"
echo 'Local archive capacity: both oversized exports rejected; synthetic padding rolled back, original three-version chain retained.'


# Verify the existing approved non-QA retrieval route using a distinct
# authenticated supervisor-only identity. This is not a new report-writer role.
reader_email=ci-certificate-reader@lablogic.test
reader_signup=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$reader_email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI Certificate Reader"}}')")
reader_id=$(jq -er '.user.id // .id' <<<"$reader_signup")
[[ "$reader_id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
"${db[@]}" psql "${psql_args[@]}" -v reader_id="$reader_id" -v lab="$lab" <<'SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Certificate Reader'
 WHERE id=:'reader_id'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'reader_id'::uuid AND email='ci-certificate-reader@lablogic.test');
INSERT INTO public.user_roles(user_id,role,organization_id,department_id)
 SELECT p.id,'lab_supervisor',p.organization_id,'f3300000-0000-4000-8000-000000000006'::uuid
 FROM public.profiles p JOIN auth.users a ON a.id=p.id
 WHERE p.id=:'reader_id'::uuid AND p.organization_id=:'lab'::uuid AND a.email='ci-certificate-reader@lablogic.test';
COMMIT;
SQL
test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$reader_id'")" = 1
test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$reader_id' AND organization_id='$lab' AND role='lab_supervisor' AND department_id='f3300000-0000-4000-8000-000000000006'")" = 1
reader_token=$(login "$reader_email" "$password")
request "$reader_token" rest/v1/rpc/get_issued_certificate "$get_body" 200
jq -er 'fromjson | select(.version==1) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/reader-original.pdf"
cmp "$work/first.pdf" "$work/reader-original.pdf"
request "$reader_token" rest/v1/rpc/get_issued_certificate_version "$version_body" 200
jq -er 'fromjson | select(.version==3) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/reader-latest.pdf"
cmp "$work/third.pdf" "$work/reader-latest.pdf"
request "$reader_token" functions/v1/issue-certificate "$(jq --arg a "$reader_id" '.expectedActor=$a' <<<"$issue_body")" 409
request "$reader_token" functions/v1/issue-certificate "$(jq --arg a "$reader_id" '.expectedActor=$a | .expectedVersion=3 | .includeCalculated=false | .amendmentReason="Unauthorized scope change"' <<<"$issue_body")" 409
echo 'Local assigned supervisor-only retrieval: original and latest PDF byte-identical; issuance and amendment denied.'

# Exercise the exact actor-bound RPC used by the browser, not only legacy
# retrieval. A supervisor-only account is not a report-writer policy grant.
reader_body=$(jq -nc --arg a "$reader_id" --arg l "$lab" --arg p "$project" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_version:null}')
for version in 1 2 3 null; do
  case "$version" in
    1) expected=1; reference="$work/first.pdf" ;;
    2) expected=2; reference="$work/amended.pdf" ;;
    3|null) expected=3; reference="$work/third.pdf" ;;
  esac
  request "$reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --argjson v "$version" '._version=$v' <<<"$reader_body")" 200
  jq -er --arg a "$reader_id" --arg l "$lab" --arg p "$project" --arg n "$number" --argjson v "$expected" \
    'fromjson | select(.retrieved_by==$a and .organization_id==$l and .project_id==$p and .number==$n and .version==$v and .issuer_name=="CI Certificate QA") | .pdf_base64' "$work/response.json" | base64 --decode > "$work/reader-bound.pdf"
  cmp "$reference" "$work/reader-bound.pdf"
  digest=$(sha256sum "$work/reader-bound.pdf" | cut -d ' ' -f 1)
  jq -e --arg d "$digest" 'fromjson | .pdf_sha256==$d' "$work/response.json" >/dev/null
done
request "$reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --arg a "$qa_id" '._expected_actor=$a' <<<"$reader_body")" 403
request "$reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq '._expected_lab="f3300000-0000-4000-8000-000000000099"' <<<"$reader_body")" 403
request "$admin_token" rest/v1/rpc/get_issued_certificate_for_actor "$reader_body" 403
echo 'Local browser retrieval RPC: supervisor-only original, amended and latest PDF bytes/digest, actor binding and wrong-lab denial verified.'

grep -Eq "$original_limits" "$work/text.txt"
request "$admin_token" rest/v1/rpc/get_issued_certificate "$get_body" 403
echo 'Local edge issuance: actual QA authentication, corrected and measured hardness, duplicate refusal, exact original retrieval and cross-laboratory denial verified.'

# Real scope amendment; no changes to released analytical data.
version_body=$(jq -nc --arg p "$project" '{_project_id:$p,_version:null}')
amend_body=$(jq '. + {includeCalculated:false,expectedVersion:1,amendmentReason:"Correct reporting scope"}' <<<"$issue_body")
request "$admin_token" functions/v1/issue-certificate "$amend_body" 409
request "$qa_token" functions/v1/issue-certificate "$(jq '.amendmentReason=""' <<<"$amend_body")" 400
request "$qa_token" functions/v1/issue-certificate "$(jq '.includeCalculated=true' <<<"$amend_body")" 409
request "$qa_token" functions/v1/issue-certificate "$amend_body" 200
jq -e --arg number "$number" '.number==$number and .version==2' "$work/response.json" >/dev/null
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$version_body" 200
jq -er 'fromjson | select(.version==2 and .include_calculated==false) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/amended.pdf"
pdftotext "$work/amended.pdf" "$work/amended.txt"
grep -Fq 'AMENDED CERTIFICATE - supersedes version 1' "$work/amended.txt"
grep -Fq 'Correct reporting scope' "$work/amended.txt"
grep -Fq 'Sampled by: Synthetic Sampler | Company: Synthetic Sampling Co' "$work/amended.txt"
grep -Fq 'Containers: Glass, Plastic | Count: 2' "$work/amended.txt"
grep -Fq 'Result: 150 mg/L as CaCO3' "$work/amended.txt"
grep -Eq "$original_limits" "$work/amended.txt"
if grep -Fq 'HARD-M-CI-V2' "$work/amended.txt"; then exit 1; fi
if grep -Fq '174.3 mg/L as CaCO3' "$work/amended.txt" || grep -Fq '149.3 mg/L as CaCO3' "$work/amended.txt"; then exit 1; fi
request "$qa_token" functions/v1/issue-certificate "$amend_body" 409
request "$admin_token" rest/v1/rpc/get_issued_certificate_version "$version_body" 403
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$(jq '._version=1' <<<"$version_body")" 200
jq -er 'fromjson | select(.version==1 and .include_calculated==true) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/old.pdf"
cmp "$work/first.pdf" "$work/old.pdf"
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$(jq '._version=2' <<<"$version_body")" 200
jq -er 'fromjson | select(.version==2) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/amended-again.pdf"
cmp "$work/amended.pdf" "$work/amended-again.pdf"
echo 'Local scope amendment: reasoned QA authorization, prior version reference, stale/no-op refusal, cross-lab denial, measured-only PDF and byte-identical prior/current retrieval verified.'

# Reinclude the approved calculated value in a further authorized version.
# This must not resurrect the superseded 149.3 result or replace either PDF.
third_body=$(jq '. + {includeCalculated:true,expectedVersion:2,amendmentReason:"Restore approved calculated scope"}' <<<"$issue_body")
request "$qa_token" functions/v1/issue-certificate "$third_body" 200
jq -e --arg number "$number" '.number==$number and .version==3' "$work/response.json" >/dev/null
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$version_body" 200
jq -er 'fromjson | select(.version==3 and .include_calculated==true) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/third.pdf"
pdftotext "$work/third.pdf" "$work/third.txt"
grep -Fq 'AMENDED CERTIFICATE - supersedes version 2' "$work/third.txt"
grep -Fq 'Result: 174.3 mg/L as CaCO3' "$work/third.txt"
grep -Fq 'Result: 150 mg/L as CaCO3' "$work/third.txt"
grep -Eq "$original_limits" "$work/third.txt"
if grep -Fq 'HARD-M-CI-V2' "$work/third.txt"; then exit 1; fi
if grep -Fq '149.3 mg/L as CaCO3' "$work/third.txt"; then exit 1; fi
request "$qa_token" rest/v1/rpc/get_issued_certificate_version "$(jq '._version=2' <<<"$version_body")" 200
jq -er 'fromjson | select(.version==2) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/second-after-third.pdf"
cmp "$work/amended.pdf" "$work/second-after-third.pdf"
retrieve "$work/original-after-third.pdf"
cmp "$work/first.pdf" "$work/original-after-third.pdf"
# Check archives using the synthetic fixture's original administrator context
# inside the ephemeral local database (never a hosted SQL connection).
"${db[@]}" psql "${psql_args[@]}" <<'SQL' > "$work/archive-check.txt"
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
WITH project_archive AS (
 SELECT public.export_released_project_records('f3300000-0000-4000-8000-000000000008')::jsonb a
), lab_archive AS (SELECT public.export_laboratory_records()::jsonb a)
SELECT (jsonb_array_length(p.a->'certificate_amendments')=2
 AND jsonb_array_length(l.a->'certificate_amendments')=2
 AND p.a->'certificate_amendments'=l.a->'certificate_amendments'
 -- Both export routes must preserve the synthetic corrected analytical history,
 -- not merely the PDF bytes. Compare complete JSONB rows (no floating-point conversion).
 AND (l.a->'samples') @> (p.a->'samples')
 AND (l.a->'results') @> (p.a->'results')
 AND (l.a->'approval_snapshots') @> (p.a->'approval_snapshots')
 AND (l.a->'result_calculation_provenance') @> (p.a->'calculation_provenance')
 AND jsonb_array_length(p.a->'samples')=1
 AND jsonb_array_length(p.a->'results')=4
 AND jsonb_array_length(p.a->'approval_snapshots')=6
 AND jsonb_array_length(p.a->'calculation_provenance')=2
 AND EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.a->'results') r
   WHERE r->>'id'='f3300000-0000-4000-8000-000000000020'
     AND r->'canonical_value'='174.3'::jsonb AND r->'is_calculated'='true'::jsonb
     AND EXISTS (SELECT 1 FROM jsonb_array_elements(p.a->'calculation_provenance') q
       WHERE q->>'id'=r->>'calculation_provenance_id' AND q->>'result_id'=r->>'id'
         AND q->'output_value'='174.3'::jsonb)
 )
 AND EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.a->'approval_snapshots') a
   WHERE a->>'result_id'='f3300000-0000-4000-8000-000000000020'
     AND a->'analytical_value'->'canonical_value'='149.3'::jsonb
 )
 AND EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.a->'calculation_provenance') q
   WHERE q->'output_value'='149.3'::jsonb
 )
 AND NOT EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.a->'calculation_provenance') q
   CROSS JOIN LATERAL jsonb_array_elements(q->'input_snapshots') i
   WHERE NOT EXISTS (
     SELECT 1 FROM jsonb_array_elements(p.a->'approval_snapshots') a
     WHERE a->>'result_id'=i->>'result_id'
       AND (a->>'approved_at')::timestamptz=(i->>'approved_at')::timestamptz
       AND a->>'approved_by'=i->>'approved_by'
       AND a->>'sample_id'=q->>'sample_id'
       AND a->'metadata'=i->'metadata'
       AND a->'analytical_value'=i->'analytical_value'
       AND a->'analytical_value'->'is_calculated'='false'::jsonb
   )
 )
 AND (l.a->'issued_certificates') @> jsonb_build_array(p.a->'issued_certificate')
 AND p.a->'issued_certificate'->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',1)::jsonb->>'pdf_base64'
 AND p.a->'certificate_amendments'->0->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)::jsonb->>'pdf_base64'
 AND p.a->'certificate_amendments'->1->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',3)::jsonb->>'pdf_base64')::text
FROM project_archive p CROSS JOIN lab_archive l;
ROLLBACK;
SQL
grep -Fxq 'true' "$work/archive-check.txt"
echo 'Local version chain: corrected hardness restored in version 3, earlier versions immutable, project and laboratory archives retain actual amended PDFs.'

# Capacity test: store two synthetic padded artifacts through the same authorized
# server RPC, solely in a transaction that is rolled back before the restore.
# The padded bytes exercise size handling, not PDF rendering or client delivery.
"${db[@]}" psql "${psql_args[@]}" -v qa_id="$qa_id" <<'SQL' > "$work/oversize-check.txt"
BEGIN;
SET LOCAL ROLE service_role;
SELECT public.store_certificate_amendment(:'qa_id'::uuid,
 'f3300000-0000-4000-8000-000000000008',false,3,'Synthetic archive capacity test',
 public.certificate_amendment_source(:'qa_id'::uuid,'f3300000-0000-4000-8000-000000000008',false,3,'Synthetic archive capacity test'),
 encode(convert_to('%PDF-'||repeat('0',8000000),'UTF8'),'base64'));
SELECT public.store_certificate_amendment(:'qa_id'::uuid,
 'f3300000-0000-4000-8000-000000000008',true,4,'Synthetic archive capacity test',
 public.certificate_amendment_source(:'qa_id'::uuid,'f3300000-0000-4000-8000-000000000008',true,4,'Synthetic archive capacity test'),
 encode(convert_to('%PDF-'||repeat('0',8000000),'UTF8'),'base64'));
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
DO $test$
BEGIN
 BEGIN
  PERFORM public.export_released_project_records('f3300000-0000-4000-8000-000000000008');
  RAISE EXCEPTION 'Oversized project archive unexpectedly succeeded';
 EXCEPTION WHEN SQLSTATE '54000' THEN NULL;
 END;
 BEGIN
  PERFORM public.export_laboratory_records();
  RAISE EXCEPTION 'Oversized laboratory archive unexpectedly succeeded';
 EXCEPTION WHEN SQLSTATE '54000' THEN NULL;
 END;
END;
$test$;
ROLLBACK;
SELECT count(*)=2 FROM public.issued_certificate_amendments WHERE project_id='f3300000-0000-4000-8000-000000000008';
SQL
grep -Fxq 't' "$work/oversize-check.txt"
echo 'Local archive capacity: both oversized exports rejected; synthetic padding rolled back, original three-version chain retained.'


# Verify the existing approved non-QA retrieval route using a distinct
# authenticated supervisor-only identity. This is not a new report-writer role.
reader_email=ci-certificate-reader@lablogic.test
reader_signup=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$reader_email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI Certificate Reader"}}')")
reader_id=$(jq -er '.user.id // .id' <<<"$reader_signup")
[[ "$reader_id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
"${db[@]}" psql "${psql_args[@]}" -v reader_id="$reader_id" -v lab="$lab" <<'SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Certificate Reader'
 WHERE id=:'reader_id'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'reader_id'::uuid AND email='ci-certificate-reader@lablogic.test');
INSERT INTO public.user_roles(user_id,role,organization_id,department_id)
 SELECT p.id,'lab_supervisor',p.organization_id,'f3300000-0000-4000-8000-000000000006'::uuid
 FROM public.profiles p JOIN auth.users a ON a.id=p.id
 WHERE p.id=:'reader_id'::uuid AND p.organization_id=:'lab'::uuid AND a.email='ci-certificate-reader@lablogic.test';
COMMIT;
SQL
test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$reader_id'")" = 1
test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$reader_id' AND organization_id='$lab' AND role='lab_supervisor' AND department_id='f3300000-0000-4000-8000-000000000006'")" = 1
reader_token=$(login "$reader_email" "$password")
request "$reader_token" rest/v1/rpc/get_issued_certificate "$get_body" 200
jq -er 'fromjson | select(.version==1) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/reader-original.pdf"
cmp "$work/first.pdf" "$work/reader-original.pdf"
request "$reader_token" rest/v1/rpc/get_issued_certificate_version "$version_body" 200
jq -er 'fromjson | select(.version==3) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/reader-latest.pdf"
cmp "$work/third.pdf" "$work/reader-latest.pdf"
request "$reader_token" functions/v1/issue-certificate "$(jq --arg a "$reader_id" '.expectedActor=$a' <<<"$issue_body")" 409
request "$reader_token" functions/v1/issue-certificate "$(jq --arg a "$reader_id" '.expectedActor=$a | .expectedVersion=3 | .includeCalculated=false | .amendmentReason="Unauthorized scope change"' <<<"$issue_body")" 409
echo 'Local assigned supervisor-only retrieval: original and latest PDF byte-identical; issuance and amendment denied.'

# Exercise the exact actor-bound RPC used by the browser, not only legacy
# retrieval. A supervisor-only account is not a report-writer policy grant.
reader_body=$(jq -nc --arg a "$reader_id" --arg l "$lab" --arg p "$project" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_version:null}')
for version in 1 2 3 null; do
  case "$version" in
    1) expected=1; reference="$work/first.pdf" ;;
    2) expected=2; reference="$work/amended.pdf" ;;
    3|null) expected=3; reference="$work/third.pdf" ;;
  esac
  request "$reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --argjson v "$version" '._version=$v' <<<"$reader_body")" 200
  jq -er --arg a "$reader_id" --arg l "$lab" --arg p "$project" --arg n "$number" --argjson v "$expected" \
    'fromjson | select(.retrieved_by==$a and .organization_id==$l and .project_id==$p and .number==$n and .version==$v and .issuer_name=="CI Certificate QA") | .pdf_base64' "$work/response.json" | base64 --decode > "$work/reader-bound.pdf"
  cmp "$reference" "$work/reader-bound.pdf"
  digest=$(sha256sum "$work/reader-bound.pdf" | cut -d ' ' -f 1)
  jq -e --arg d "$digest" 'fromjson | .pdf_sha256==$d' "$work/response.json" >/dev/null
done
request "$reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --arg a "$qa_id" '._expected_actor=$a' <<<"$reader_body")" 403
request "$reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq '._expected_lab="f3300000-0000-4000-8000-000000000099"' <<<"$reader_body")" 403
request "$admin_token" rest/v1/rpc/get_issued_certificate_for_actor "$reader_body" 403
echo 'Local browser retrieval RPC: supervisor-only original, amended and latest PDF bytes/digest, actor binding and wrong-lab denial verified.'
