#!/usr/bin/env bash
# Exercise the real edge function against only the disposable CI stack.
set -Eeuo pipefail
set +x
# Fail closed: report source file, function and line but never expanded commands or tokens.
trap 'rc=$?; printf "Local certificate verification failed at %s:%s (%s, exit %s)\n" "${BASH_SOURCE[0]##*/}" "$LINENO" "${FUNCNAME[0]:-main}" "$rc" >&2; exit "$rc"' ERR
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
# Only emit an error classification, never the raw body, request, token or credentials.
redacted_http_error_code() {
  local code
  code=$(jq -r 'if type=="object" then (.code // .error_code // empty) else empty end' "$1" 2>/dev/null || true)
  if [[ "$code" =~ ^([A-Z0-9]{5}|[A-Z]{5}[0-9]{3}|[a-z_]{3,40})$ ]]; then
    printf '%s' "$code"
  else
    printf 'unclassified'
  fi
}
login() {
  local response http token
  response=$(mktemp "$work/login.XXXXXX")
  http=$(curl "${H[@]}" --output "$response" --write-out '%{http_code}' "$api/auth/v1/token?grant_type=password" --data "$(jq -nc --arg e "$1" --arg p "$2" '{email:$e,password:$p}')")
  if [ "$http" != 200 ]; then
    printf 'Synthetic sign-in failed: HTTP %s, code %s\n' "$http" "$(redacted_http_error_code "$response")" >&2
    rm -f "$response"
    return 1
  fi
  if ! token=$(jq -er '.access_token | select(type=="string" and length>0)' "$response"); then
    printf 'Synthetic sign-in returned HTTP 200 without an access token\n' >&2
    rm -f "$response"
    return 1
  fi
  rm -f "$response"
  printf '%s\n' "$token"
}
qa_token=$(login "$qa_email" "$password")
admin_token=$(login "$TEST_EMAIL" "$TEST_PASSWORD")
# The edge runtime may still be booting its worker/dependencies after the local
# database reset. Probe the authenticated handler with a deliberately invalid,
# non-mutating body before exercising issuance. Never retry actual issuance.
diagnose_edge() {
  local edge_container="supabase_edge_runtime_$project_id" state logs
  state=$(docker inspect --format '{{.State.Status}}' "$edge_container" 2>/dev/null || true)
  case "$state" in
    running|created|restarting|removing|paused|exited|dead) printf 'Local edge runtime container state: %s\n' "$state" >&2 ;;
    *) printf 'Local edge runtime container state unavailable\n' >&2 ;;
  esac
  # Classify recent logs; never print their raw contents (could contain secrets).
  logs=$(docker logs --tail 200 "$edge_container" 2>&1 || true)
  if grep -Eiq 'failed to (create|boot|start) (a |the )?worker|worker boot (error|failed)|worker failed to boot' <<<"$logs"; then
    printf 'Local edge runtime diagnostic: worker boot failure detected\n' >&2
  fi
  if grep -Eiq 'module not found|failed to resolve|failed to fetch|failed to download|could not resolve|npm registry|npm package.*not found' <<<"$logs"; then
    printf 'Local edge runtime diagnostic: dependency resolution/fetch failure detected\n' >&2
  fi
  if grep -Eiq 'out of memory|memory limit|oomkilled' <<<"$logs"; then
    printf 'Local edge runtime diagnostic: resource limit detected\n' >&2
  fi
  return 0
}
edge_ready() {
  local attempt got
  for attempt in 1 2 3 4 5 6; do
    if ! got=$(curl "${H[@]}" --max-time 12 -H "Authorization: Bearer $qa_token" --output "$work/edge-ready.json" --write-out '%{http_code}' "$api/functions/v1/issue-certificate" --data '{}'); then
      got=000
    fi
    case "$got" in
      400)
        if jq -e '.error == "Project and explicit reporting decision required"' "$work/edge-ready.json" >/dev/null; then
          echo 'Local certificate edge handler ready (authenticated, invalid-input refusal verified).'
          return 0
        fi
        printf 'Local edge readiness received unexpected HTTP 400 response\n' >&2
        diagnose_edge
        return 1
        ;;
      000|502|503|504)
        printf 'Local edge readiness attempt %s/6: HTTP %s\n' "$attempt" "$got" >&2
        if [ "$attempt" != 6 ]; then sleep 5; fi
        ;;
      *)
        printf 'Local edge readiness received unexpected HTTP %s\n' "$got" >&2
        diagnose_edge
        return 1
        ;;
    esac
  done
  printf 'Local edge readiness failed after six non-mutating probes\n' >&2
  diagnose_edge
  return 1
}
edge_ready
request() {
  local token=$1 path=$2 body=$3 expected=$4 got
  got=$(curl "${H[@]}" -H "Authorization: Bearer $token" --output "$work/response.json" --write-out '%{http_code}' "$api/$path" --data "$body")
  if [ "$got" != "$expected" ]; then
    printf 'Local certificate endpoint %s: expected HTTP %s, got %s, code %s\n' "${path%%\?*}" "$expected" "$got" "$(redacted_http_error_code "$work/response.json")" >&2
    case "$got" in 502|503|504) diagnose_edge ;; esac
    return 1
  fi
}
get_body=$(jq -nc --arg p "$project" '{_project_id:$p}')
issue_body=$(jq -nc --arg p "$project" --arg a "$qa_id" --arg l "$lab" '{projectId:$p,includeCalculated:true,confirmAuthorization:true,expectedActor:$a,expectedLab:$l}')
request "$qa_token" functions/v1/issue-certificate "$(jq '.expectedActor="f3300000-0000-4000-8000-000000000002"' <<<"$issue_body")" 409
request "$qa_token" functions/v1/issue-certificate "$(jq '.expectedLab="f3300000-0000-4000-8000-000000000099"' <<<"$issue_body")" 409
request "$qa_token" rest/v1/rpc/get_issued_certificate "$get_body" 200
jq -e '. == null' "$work/response.json" >/dev/null
request "$admin_token" functions/v1/issue-certificate "$issue_body" 409
request "$qa_token" functions/v1/issue-certificate "$(jq '.confirmAuthorization=false' <<<"$issue_body")" 400
# Deliberately conflicting legacy alias: current registered name must win.
"${db[@]}" psql "${psql_args[@]}" -v lab="$lab" <<'SQL' >/dev/null
INSERT INTO public.lab_settings(organization_id,setting_key,setting_value) VALUES
 (:'lab'::uuid,'lab_name','Wrong Legacy Name'),(:'lab'::uuid,'lab_address','Synthetic laboratory address'),
 (:'lab'::uuid,'lab_phone','+234 555 0100'),(:'lab'::uuid,'lab_email','certificate@synthetic.test'),
 (:'lab'::uuid,'lab_manager_name','Synthetic manager contact'),(:'lab'::uuid,'lab_qa_contact_name','Synthetic QA contact'),
 (:'lab'::uuid,'lab_certificate_logo_rgb',repeat('/wAA',28800))
 ON CONFLICT (organization_id,setting_key) DO UPDATE SET setting_value=EXCLUDED.setting_value;
SQL
# REP-12: capture the recorded release date before any certificate request.
release_date=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT to_char(results_issued_date,'YYYY-MM-DD') FROM public.projects WHERE id='$project' AND organization_id='$lab' AND status='completed' AND released_at IS NOT NULL")
[[ "$release_date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
verify_release_date() {
  local text=$1
  grep -Fq "Recorded release date: $release_date" "$text"
  test "$(grep -Fc 'Recorded release date:' "$text")" = 1
  grep -Fq "Certificate issue date: $release_date" "$text"
  test "$(grep -Fc 'Certificate issue date:' "$text")" = 1
}
registered_name=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT name FROM public.organizations WHERE id='$lab'")
test -n "$registered_name"
request "$qa_token" functions/v1/issue-certificate "$issue_body" 200
jq -e --arg number "$number" '.number==$number' "$work/response.json" >/dev/null
retrieve() {
  request "$qa_token" rest/v1/rpc/get_issued_certificate "$get_body" 200
  jq -er 'fromjson | select(.number=="COA-F3300000000040008000000000000008" and .version==1 and .issuer_name=="CI Certificate QA") | .pdf_base64' "$work/response.json" | base64 --decode > "$1"
}
retrieve "$work/first.pdf"
# Confirm the image in the real issued PDF contains the original fixed RGB pixels.
verify_certificate_logo() {
  local pdf=$1 label=$2
  pdfimages -f 1 -l 1 "$pdf" "$work/logo-$label"
  python3 - "$work" "$label" <<'PY'
import pathlib, sys
files = list(pathlib.Path(sys.argv[1]).glob("logo-" + sys.argv[2] + "-*.ppm"))
expected = bytes((255, 0, 0)) * (240 * 120)
assert len(files) == 1, "Exactly one certificate image required"
magic, width, height, maximum, pixels = files[0].read_bytes().split(None, 4)
assert (magic, width, height, maximum) == (b"P6", b"240", b"120", b"255")
assert pixels == expected, "Issued logo differs from original raster"
PY
}
verify_certificate_logo "$work/first.pdf" original
pdftotext "$work/first.pdf" "$work/text.txt"
verify_release_date "$work/text.txt"
grep -Fq "$registered_name" "$work/text.txt"
# Poppler extracts every page of the actual issued artifact. Every page must
# identify the registered lab and certificate, not an optional contact field.
python3 - "$work/text.txt" "$registered_name" <<'PY'
import pathlib, sys
pages = [p for p in pathlib.Path(sys.argv[1]).read_text().split("\f") if p.strip()]
assert pages
for page in pages:
    text = " ".join(page.split())
    assert "Laboratory: " + sys.argv[2] in text, "Registered lab footer missing"
    assert "Certificate of analysis: COA-F3300000000040008000000000000008 | Version 1 | Page " in text, "Certificate footer missing"
PY
grep -Fq 'Laboratory address: Synthetic laboratory address' "$work/text.txt"
grep -Fq 'Laboratory phone: +234 555 0100' "$work/text.txt"
grep -Fq 'Laboratory email: certificate@synthetic.test' "$work/text.txt"
if grep -Fq 'Wrong Legacy Name' "$work/text.txt"; then exit 1; fi
grep -Fq 'Recorded laboratory manager (contact): Synthetic manager contact' "$work/text.txt"
grep -Fq 'Recorded QA contact: Synthetic QA contact' "$work/text.txt"
grep -Fq 'Authenticated QA issuance authorization: CI Certificate QA' "$work/text.txt"
grep -Fq 'Number of samples: 1' "$work/text.txt"
grep -Fq 'Sampled by: Synthetic Sampler | Company: Synthetic Sampling Co' "$work/text.txt"
grep -Fq 'Sampling type: grab | Time: 09:15:00' "$work/text.txt"
grep -Fq 'Containers: Glass, Plastic | Count: 2' "$work/text.txt"
grep -Fq 'Sample condition: glass: seal_broken; plastic: intact' "$work/text.txt"
grep -Fq 'Preservation: Ice (4 C)' "$work/text.txt"
grep -Fq 'Result: 174.3 mg/L as CaCO3' "$work/text.txt"
grep -Fq 'Result: 150.0 mg/L as CaCO3' "$work/text.txt"
grep -Fiq 'Total Hardness (TH) - calculated' "$work/text.txt"
grep -Fiq 'Total Hardness (TH) - measured' "$work/text.txt"
if grep -Fq '149.3 mg/L as CaCO3' "$work/text.txt"; then exit 1; fi
request "$qa_token" functions/v1/issue-certificate "$issue_body" 409
retrieve "$work/second.pdf"
cmp "$work/first.pdf" "$work/second.pdf"
# Later settings changes must not relabel the stored original or a scope amendment.
"${db[@]}" psql "${psql_args[@]}" -c "UPDATE public.lab_settings SET setting_value='changed@synthetic.test' WHERE organization_id='$lab' AND setting_key='lab_email'; UPDATE public.lab_settings SET setting_value='New manager contact' WHERE organization_id='$lab' AND setting_key='lab_manager_name'; UPDATE public.lab_settings SET setting_value=repeat('AAD/',28800) WHERE organization_id='$lab' AND setting_key='lab_certificate_logo_rgb'" >/dev/null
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
verify_certificate_logo "$work/amended.pdf" amended
pdftotext "$work/amended.pdf" "$work/amended.txt"
verify_release_date "$work/amended.txt"
grep -Fq "$registered_name" "$work/amended.txt"
grep -Fq 'Laboratory email: certificate@synthetic.test' "$work/amended.txt"
grep -Fq 'Recorded laboratory manager (contact): Synthetic manager contact' "$work/amended.txt"
if grep -Fq 'New manager contact' "$work/amended.txt"; then exit 1; fi
if grep -Fq 'changed@synthetic.test' "$work/amended.txt"; then exit 1; fi
grep -Fq 'AMENDED CERTIFICATE - supersedes version 1' "$work/amended.txt"
grep -Fq 'Correct reporting scope' "$work/amended.txt"
grep -Fq 'Sampled by: Synthetic Sampler | Company: Synthetic Sampling Co' "$work/amended.txt"
grep -Fq 'Containers: Glass, Plastic | Count: 2' "$work/amended.txt"
grep -Fq 'Sample condition: glass: seal_broken; plastic: intact' "$work/amended.txt"
grep -Fq 'Preservation: Ice (4 C)' "$work/amended.txt"
grep -Fq 'Result: 150.0 mg/L as CaCO3' "$work/amended.txt"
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
verify_certificate_logo "$work/third.pdf" third
pdftotext "$work/third.pdf" "$work/third.txt"
verify_release_date "$work/third.txt"
grep -Fq 'Sample condition: glass: seal_broken; plastic: intact' "$work/third.txt"
grep -Fq 'Preservation: Ice (4 C)' "$work/third.txt"
grep -Fq 'AMENDED CERTIFICATE - supersedes version 2' "$work/third.txt"
grep -Fq 'Result: 174.3 mg/L as CaCO3' "$work/third.txt"
grep -Fq 'Result: 150.0 mg/L as CaCO3' "$work/third.txt"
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
 SELECT public.export_released_project_records('f3300000-0000-4000-8000-000000000008')::jsonb AS doc
), lab_archive AS (SELECT public.export_laboratory_records()::jsonb AS doc)
-- Preserve every exact archive predicate; report only the failed names, not data.
SELECT CASE WHEN count(*)=19 AND bool_and(checks.ok IS TRUE) THEN 'true'
       ELSE 'archive assertions failed: ' || coalesce(
         string_agg(checks.label, ', ' ORDER BY checks.label) FILTER (WHERE checks.ok IS NOT TRUE),
         'unexpected_check_count') END
FROM project_archive p CROSS JOIN lab_archive l
CROSS JOIN LATERAL (VALUES
 ('project_amendment_count', (jsonb_array_length(p.doc->'certificate_amendments')=2)),
 ('laboratory_amendment_count', (jsonb_array_length(l.doc->'certificate_amendments')=2)),
 ('amendment_records_equal', (p.doc->'certificate_amendments'=l.doc->'certificate_amendments')),
 ('lab_contains_project_samples', ((l.doc->'samples') @> (p.doc->'samples'))),
 ('lab_contains_project_results', ((l.doc->'results') @> (p.doc->'results'))),
 ('lab_contains_project_approval_snapshots', ((l.doc->'approval_snapshots') @> (p.doc->'approval_snapshots'))),
 ('lab_contains_project_calculation_provenance', ((l.doc->'result_calculation_provenance') @> (p.doc->'calculation_provenance'))),
 ('project_sample_count', (jsonb_array_length(p.doc->'samples')=1)),
 ('project_result_count', (jsonb_array_length(p.doc->'results')=4)),
 ('project_approval_count', (jsonb_array_length(p.doc->'approval_snapshots')=6)),
 ('project_calculation_count', (jsonb_array_length(p.doc->'calculation_provenance')=2)),
 ('current_calculation_and_provenance', (EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.doc->'results') r
   WHERE r->>'id'='f3300000-0000-4000-8000-000000000020'
     AND r->'canonical_value'='174.266'::jsonb AND r->'is_calculated'='true'::jsonb
     AND EXISTS (SELECT 1 FROM jsonb_array_elements(p.doc->'calculation_provenance') q
       WHERE q->>'id'=r->>'calculation_provenance_id' AND q->>'result_id'=r->>'id'
         AND q->'output_value'='174.266'::jsonb)
 ))),
 ('historical_approval_value', (EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.doc->'approval_snapshots') AS snap(entry)
   WHERE snap.entry->>'result_id'='f3300000-0000-4000-8000-000000000020'
     AND snap.entry->'analytical_value'->'canonical_value'='149.296'::jsonb
 ))),
 ('historical_calculation_value', (EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.doc->'calculation_provenance') q
   WHERE q->'output_value'='149.296'::jsonb
 ))),
 ('historical_input_approval_identity_and_values', (NOT EXISTS (
   SELECT 1 FROM jsonb_array_elements(p.doc->'calculation_provenance') q
   CROSS JOIN LATERAL jsonb_array_elements(q->'input_snapshots') i
   WHERE NOT EXISTS (
     SELECT 1 FROM jsonb_array_elements(p.doc->'approval_snapshots') AS snap(entry)
     WHERE snap.entry->>'result_id'=i->>'result_id'
       AND (snap.entry->>'approved_at')::timestamptz=(i->>'approved_at')::timestamptz
       AND snap.entry->>'approved_by'=i->>'approved_by'
       AND snap.entry->>'sample_id'=q->>'sample_id'
       AND snap.entry->'metadata'=i->'metadata'
       AND snap.entry->'analytical_value'=i->'analytical_value'
       AND snap.entry->'analytical_value'->'is_calculated'='false'::jsonb
   )
 ))),
 ('lab_contains_original_certificate', ((l.doc->'issued_certificates') @> jsonb_build_array(p.doc->'issued_certificate'))),
 ('original_pdf_matches_retrieval', (p.doc->'issued_certificate'->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',1)::jsonb->>'pdf_base64')),
 ('version_2_pdf_matches_retrieval', (p.doc->'certificate_amendments'->0->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)::jsonb->>'pdf_base64')),
 ('version_3_pdf_matches_retrieval', (p.doc->'certificate_amendments'->1->>'pdf_base64'=public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',3)::jsonb->>'pdf_base64'))
) AS checks(label,ok);
ROLLBACK;
SQL
if ! grep -Fxq 'true' "$work/archive-check.txt"; then
  grep -E '^archive assertions failed: [a-z0-9_ ,]+$' "$work/archive-check.txt" >&2 || true
  exit 1
fi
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

# Exercise one complete synthetic report spanning all three departments.
source scripts/ci-local-three-department-certificate.sh

# CFG-06: carry the exact browser-created APHA configuration through separate
# authenticated review, QA approval, release and the actual immutable PDF.
verify_browser_apha_certificate() {
  local p=f1801000-0000-4000-8000-000000000006
  local l a d result reviewer qa reviewer_email qa_address token body retrieval
  l=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT o.id FROM public.organizations o JOIN public.projects p ON p.organization_id=o.id WHERE o.slug='ci-browser-environmental' AND p.id='$p' AND p.code='CI-APHA'")
  [[ "$l" =~ ^[a-f0-9-]{36}$ ]]
  a=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT p.id FROM public.profiles p JOIN public.user_roles u ON u.user_id=p.id JOIN auth.users au ON au.id=p.id WHERE p.organization_id='$l' AND u.organization_id='$l' AND u.role='admin' AND au.email='ci-browser-founder@lablogic.test'")
  d=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT id FROM public.departments WHERE organization_id='$l' AND slug='wet-chemistry'")
  [[ "$a" =~ ^[a-f0-9-]{36}$ && "$d" =~ ^[a-f0-9-]{36}$ ]]
  result=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT r.id FROM public.results r JOIN public.samples s ON s.id=r.sample_id JOIN public.parameter_configs c ON c.id=r.parameter_config_id JOIN public.parameters pa ON pa.id=c.parameter_id JOIN public.methods m ON m.id=c.method_id JOIN auth.users au ON au.id=r.entered_by WHERE s.project_id='$p' AND r.organization_id='$l' AND c.organization_id='$l' AND pa.organization_id='$l' AND m.organization_id='$l' AND r.status='pending_review' AND r.canonical_value=1.23 AND pa.abbreviation='CIC-A' AND pa.department_id='$d' AND m.code='APHA 4500 CI' AND c.mdl=0.14 AND c.loq=0.42 AND au.email='ci-browser-invited-analyst@lablogic.test'")
  [[ "$result" =~ ^[a-f0-9-]{36}$ ]]
  reviewer_email=ci-apha-reviewer@lablogic.test
  qa_address=ci-apha-qa@lablogic.test
  reviewer=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$reviewer_email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI APHA Reviewer"}}')" | jq -er '.user.id // .id')
  qa=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$qa_address" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI APHA QA"}}')" | jq -er '.user.id // .id')
  [[ "$reviewer" =~ ^[a-f0-9-]{36}$ && "$qa" =~ ^[a-f0-9-]{36}$ ]]
  test "$reviewer" != "$qa"
  "${db[@]}" psql "${psql_args[@]}" -v l="$l" -v d="$d" -v a="$a" -v reviewer="$reviewer" -v qa="$qa" -v r="$result" -v p="$p" <<'APHA_SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'l'::uuid,full_name='CI APHA Reviewer'
 WHERE id=:'reviewer'::uuid AND organization_id IS NULL AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'reviewer'::uuid AND email='ci-apha-reviewer@lablogic.test');
UPDATE public.profiles SET organization_id=:'l'::uuid,full_name='CI APHA QA'
 WHERE id=:'qa'::uuid AND organization_id IS NULL AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'qa'::uuid AND email='ci-apha-qa@lablogic.test');
INSERT INTO public.user_roles(user_id,role,organization_id,department_id)
 SELECT id,'lab_supervisor',organization_id,:'d'::uuid FROM public.profiles WHERE id=:'reviewer'::uuid AND organization_id=:'l'::uuid;
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT id,'qa_officer',organization_id FROM public.profiles WHERE id=:'qa'::uuid AND organization_id=:'l'::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'reviewer','role','authenticated')::text,true);
UPDATE public.results SET status='reviewed' WHERE id=:'r'::uuid AND organization_id=:'l'::uuid AND status='pending_review';
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'qa','role','authenticated')::text,true);
UPDATE public.results SET status='approved' WHERE id=:'r'::uuid AND organization_id=:'l'::uuid AND status='reviewed';
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'a','role','authenticated')::text,true);
SELECT public.release_project_for_actor(:'a',:'l',:'p','Synthetic APHA configuration propagation');
COMMIT;
APHA_SQL
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$reviewer'")" = 1
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$qa'")" = 1
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id JOIN public.projects p ON p.id=s.project_id WHERE r.id='$result' AND r.reviewed_by='$reviewer' AND r.approved_by='$qa' AND r.entered_by NOT IN ('$reviewer','$qa') AND r.status='approved' AND s.status='released' AND p.status='completed' AND p.released_at IS NOT NULL")" = 1
  token=$(login "$qa_address" "$password")
  body=$(jq -nc --arg p "$p" --arg a "$qa" --arg l "$l" '{projectId:$p,includeCalculated:false,confirmAuthorization:true,expectedActor:$a,expectedLab:$l}')
  request "$token" functions/v1/issue-certificate "$body" 200
  retrieval=$(jq -nc --arg p "$p" --arg a "$qa" --arg l "$l" '{_project_id:$p,_expected_actor:$a,_expected_lab:$l,_version:1}')
  request "$token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 200
  jq -er --arg p "$p" --arg l "$l" 'fromjson | select(.project_id==$p and .organization_id==$l and .version==1 and .issuer_name=="CI APHA QA") | .pdf_base64' "$work/response.json" | base64 --decode > "$work/apha.pdf"
  pdftotext "$work/apha.pdf" "$work/apha.txt"
  grep -Fq 'CI Compact Analyte (CIC-A) - measured' "$work/apha.txt"
  grep -Fq 'Result: 1.23 mg/L' "$work/apha.txt"
  grep -Eq 'MDL: 0\.140* \| LOQ: 0\.420* \| Method: APHA 4500 CI' "$work/apha.txt"
  echo 'CFG-06: exact UI-created and edited APHA configuration propagated through independent authenticated approval and actual edge-issued PDF.'

  # REP-06: exercise the real edge renderer and immutable storage for a
  # corrected measured value on the isolated APHA fixture.
  local analyst correction source_hash corrected_hash original_date
  analyst=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT entered_by FROM public.results WHERE id='$result' AND organization_id='$l'")
  [[ "$analyst" =~ ^[a-f0-9-]{36}$ && "$analyst" != "$reviewer" && "$analyst" != "$qa" ]]
  correction=f1801000-0000-4000-8000-000000000016
  source_hash=$(sha256sum "$work/apha.pdf" | cut -d ' ' -f1)
  original_date=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT manifest->>'release_date' FROM public.issued_certificates WHERE project_id='$p' AND organization_id='$l'")
  test -n "$original_date"
  body=$(jq -nc --arg p "$p" --arg a "$qa" --arg l "$l" --arg q "$correction" --arg h "$source_hash" --arg r "$result" '{_project_id:$p,_expected_actor:$a,_expected_lab:$l,_request_id:$q,_source_version:1,_source_pdf_sha256:$h,_result_ids:[$r],_reason:"CI APHA correction"}')
  request "$token" rest/v1/rpc/request_analytical_amendment_for_actor "$body" 200
  jq -e --arg q "$correction" '.==$q' "$work/response.json" >/dev/null
  body=$(jq -nc --arg p "$p" --arg a "$qa" --arg l "$l" --arg q "$correction" --arg h "$source_hash" '{projectId:$p,includeCalculated:false,confirmAuthorization:true,expectedActor:$a,expectedLab:$l,analyticalAmendment:{requestId:$q,sourceVersion:1,sourceHash:$h,reason:"CI APHA correction"}}')
  request "$token" functions/v1/issue-certificate "$body" 409
  "${db[@]}" psql "${psql_args[@]}" -v l="$l" -v p="$p" -v d="$d" -v analyst="$analyst" -v reviewer="$reviewer" -v qa="$qa" -v r="$result" -v q="$correction" -v h="$source_hash" <<'AMEND_SQL' >"$work/apha-correction-actors.txt"
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'analyst','role','authenticated')::text,true);
SELECT public.record_analytical_amendment_candidate_for_actor(:'analyst',:'l',:'p',:'d',:'q',:'r',1,:'h',0,'1.24','Verified original bench record')=1;
RESET ROLE;
SELECT public.analytical_amendment_review_state(:'q',:'r',1)->>'token' AS proof \gset
SET LOCAL ROLE authenticated;
SELECT public.transition_analytical_amendment_for_actor(:'analyst',:'l',:'p',:'q',:'r',1,0,:'proof','submitted','Independent review required')=1;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'reviewer','role','authenticated')::text,true);
SELECT public.transition_analytical_amendment_for_actor(:'reviewer',:'l',:'p',:'q',:'r',1,1,:'proof','reviewed','Bench record and method checked')=2;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',:'qa','role','authenticated')::text,true);
SELECT public.transition_analytical_amendment_for_actor(:'qa',:'l',:'p',:'q',:'r',1,2,:'proof','approved','Independent QA reviewed exact candidate')=3;
COMMIT;
AMEND_SQL
  test "$(grep -Fxc t "$work/apha-correction-actors.txt")" = 4
  request "$token" functions/v1/issue-certificate "$body" 200
  jq -e --arg q "$correction" '.version==2 and .requestId==$q' "$work/response.json" >/dev/null
  request "$token" functions/v1/issue-certificate "$body" 409
  request "$token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq '._version=2' <<<"$retrieval")" 200
  corrected_hash=$(jq -er 'fromjson|.pdf_sha256' "$work/response.json")
  jq -er 'fromjson|select(.version==2)|.pdf_base64' "$work/response.json" | base64 --decode >"$work/apha-amended.pdf"
  test "$corrected_hash" != "$source_hash"
  test "$(sha256sum "$work/apha-amended.pdf"|cut -d ' ' -f1)" = "$corrected_hash"
  pdftotext "$work/apha-amended.pdf" "$work/apha-amended.txt"
  grep -Fq 'AMENDED CERTIFICATE - supersedes version 1' "$work/apha-amended.txt"
  grep -Fq 'Result: 1.24 mg/L' "$work/apha-amended.txt"
  grep -Fq 'Reason (analytical correction): CI APHA correction' "$work/apha-amended.txt"
  request "$token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 200
  jq -er 'fromjson|select(.version==1)|.pdf_base64' "$work/response.json" | base64 --decode >"$work/apha-original-retrieved.pdf"
  cmp "$work/apha.pdf" "$work/apha-original-retrieved.pdf"
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.results r JOIN public.issued_certificate_amendments c ON c.project_id='$p' AND c.organization_id=r.organization_id AND c.version=2 WHERE r.id='$result' AND r.canonical_value=1.23 AND r.status='approved' AND c.manifest->>'amendment_kind'='analytical' AND c.manifest->>'analytical_source_pdf_sha256'='$source_hash' AND c.manifest->>'release_date'='$original_date'")" = 1
  echo 'REP-06: actual edge analytical amendment with independent actor evidence, corrected PDF bytes, source fingerprint, original date and original PDF preserved.'
}
verify_browser_apha_certificate

# Actual authenticated issuance of an interim report from a still-open project.
verify_scoped_report() {
  local l=f6300000-0000-4000-8000-000000000001 p=f6300000-0000-4000-8000-000000000010
  local sample=f6300000-0000-4000-8000-000000000011 rid=f6300000-0000-4000-8000-000000000025
  local addr=ci-scoped-qa@lablogic.test signup actor token body scope retrieval number
  test "$( "${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.projects p JOIN public.organizations o ON o.id=p.organization_id WHERE p.id='$p' AND o.id='$l' AND o.slug='scoped-report-test-lab' AND p.status='active'")" = 1
  signup=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$addr" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI Scoped QA"}}')")
  actor=$(jq -er '.user.id // .id' <<<"$signup")
  [[ "$actor" =~ ^[a-f0-9-]{36}$ ]]
  "${db[@]}" psql "${psql_args[@]}" -v actor="$actor" -v lab="$l" <<'SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Scoped QA'
 WHERE id=:'actor'::uuid AND organization_id IS NULL
 AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'actor'::uuid AND email='ci-scoped-qa@lablogic.test');
INSERT INTO public.user_roles(user_id,role,organization_id)
 SELECT p.id,'qa_officer',p.organization_id FROM public.profiles p JOIN auth.users a ON a.id=p.id
 WHERE p.id=:'actor'::uuid AND p.organization_id=:'lab'::uuid AND a.email='ci-scoped-qa@lablogic.test';
COMMIT;
SQL
  test "$( "${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.user_roles WHERE user_id='$actor' AND organization_id='$l' AND role='qa_officer'")" = 1
  token=$(login "$addr" "$password")
  body=$(jq -nc --arg p "$p" --arg a "$actor" --arg l "$l" '{_project_id:$p,_expected_actor:$a,_expected_lab:$l}')
  request "$token" rest/v1/rpc/get_scoped_report_register_for_actor "$body" 200
  scope=$(jq -er --arg s "$sample" 'select(.can_issue==true and ([.samples[]|select(.eligible==true)|.id]==[$s]))|.scope_token' "$work/response.json")
  body=$(jq -nc --arg p "$p" --arg a "$actor" --arg l "$l" --arg r "$rid" --arg s "$sample" --arg t "$scope" '{projectId:$p,includeCalculated:true,confirmAuthorization:true,expectedActor:$a,expectedLab:$l,scopedReport:{id:$r,kind:"interim",sampleIds:[$s],scopeToken:$t}}')
  request "$token" functions/v1/issue-certificate "$body" 200
  number="IR-${rid//-/}"
  number="${number^^}"
  jq -e --arg n "$number" '.number==$n' "$work/response.json" >/dev/null
  request "$token" functions/v1/issue-certificate "$body" 409
  retrieval=$(jq -nc --arg p "$p" --arg a "$actor" --arg l "$l" --arg r "$rid" '{_project_id:$p,_expected_actor:$a,_expected_lab:$l,_report_id:$r}')
  request "$token" rest/v1/rpc/get_scoped_report_for_actor "$retrieval" 200
  jq -er --arg n "$number" 'fromjson|select(.kind=="interim" and .number==$n)|.pdf_base64' "$work/response.json" | base64 --decode > "$work/scoped.pdf"
  test "$(sha256sum "$work/scoped.pdf"|cut -d' ' -f1)" = "$(jq -er 'fromjson|.pdf_sha256' "$work/response.json")"
  pdftotext "$work/scoped.pdf" "$work/scoped.txt"
  grep -Fq 'INTERIM REPORT' "$work/scoped.txt"
  grep -Fq 'NOT A FINAL CERTIFICATE' "$work/scoped.txt"
  grep -Fq 'Not included: NO-TESTS' "$work/scoped.txt"
  grep -Fq 'Result: 1.20 mg/L' "$work/scoped.txt"
  if grep -Fq 'Certificate issue date:' "$work/scoped.txt"; then exit 1; fi
  test "$( "${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.projects WHERE id='$p' AND status='active' AND released_at IS NULL")" = 1
  echo 'Actual scoped interim PDF, exact stored fingerprint, duplicate refusal and unreleased project verified.'
}
verify_scoped_report

# #25: actual method-specific below-LOQ reporting through the isolated edge.
source scripts/ci-local-qualified-loq-certificate.sh
