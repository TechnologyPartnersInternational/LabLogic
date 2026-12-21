#!/usr/bin/env bash
# CI-only logical backup and restore rehearsal. No hosted connection.
set -euo pipefail
set +x
umask 077
test "${CI:-}" = true
project_id=$(sed -n 's/^project_id = "\([a-zA-Z0-9_-]*\)"$/\1/p' supabase/config.toml)
test -n "$project_id"
container="supabase_db_$project_id"
test "$(docker inspect --format '{{.State.Running}}' "$container")" = true
# Read only the ephemeral container's initialization password, inside the
# container; no host DB URL, printed credentials, or interactive prompts.
# A failed authentication must stop before any dump or database creation.
db=(docker exec -i "$container" sh -c 'set -eu; export PGPASSWORD="${POSTGRES_PASSWORD:?Local database password unavailable}"; exec "$@"' sh)
connection=(-w -h /var/run/postgresql -U supabase_admin)
psql_args=(-X "${connection[@]}" -v ON_ERROR_STOP=1 -At)
source_db=postgres
restore_db=lablogic_ci_restore
test "$source_db" != "$restore_db"
check="SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory'"
test "$("${db[@]}" psql "${psql_args[@]}" -d "$source_db" -c "$check")" = 1
# Reuse the tested synthetic calculation workflow. The normal pgTAP suite
# rolls it back; here alone, in CI's disposable source, keep the fixture.
fixture=supabase/tests/calculated_hardness.test.sql
test "$(head -n 1 "$fixture")" = 'BEGIN;'
test "$(tail -n 1 "$fixture")" = 'ROLLBACK;'
test "$(grep -c '^ROLLBACK;$' "$fixture")" = 1
tmp=$(mktemp)
tap=$(mktemp)
created=false
cleanup() {
  if [ "$created" = true ]; then
    "${db[@]}" dropdb "${connection[@]}" --if-exists "$restore_db" || { rm -f "$tmp" "$tap"; return 1; }
  fi
  rm -f "$tmp" "$tap"
}
trap cleanup EXIT
# In integrated CI, stop the fixture before its synthetic PDF stub is stored.
# The normal pgTAP suite still exercises the separate storage/RPC tests.
edge=${CI_CERTIFICATE_EDGE:-0}
case "$edge" in 0|1) ;; *) exit 1 ;; esac
if [ "$edge" = 1 ]; then
  marker='-- Certificate source must select only the final approval revision and preserve measured hardness.'
  test "$(grep -Fxc -- "$marker" "$fixture")" = 1
  {
    printf '%s\n' 'SET search_path TO public, extensions;'
    awk -v marker="$marker" '$0==marker{exit}{print}' "$fixture"
    printf '%s\n' 'RESET ROLE;' 'SELECT * FROM finish();' 'COMMIT;'
  } | "${db[@]}" psql "${psql_args[@]}" -d "$source_db" > "$tap"
else
  { printf '%s\n' 'SET search_path TO public, extensions;'; sed '$s/^ROLLBACK;$/COMMIT;/' "$fixture"; } |
    "${db[@]}" psql "${psql_args[@]}" -d "$source_db" > "$tap"
fi
# pgTAP failures can be successful SQL statements; require a plan and reject
# any failing TAP assertion before backing up the fixture.
grep -Eq '^[[:space:]]*1\.\.[1-9][0-9]*' "$tap"
if grep -Eq '^[[:space:]]*(not ok|Bail out!)' "$tap"; then
  echo 'Synthetic hardness fixture failed; refusing to run restore rehearsal.' >&2
  exit 1
fi
# Persist the independently reviewed and acknowledged validation fixture too.
# This remains a disposable CI database, never a hosted restore target.
validation_fixture=supabase/tests/recorded_validation_acknowledgement.test.sql
test "$(head -n 1 "$validation_fixture")" = 'BEGIN;'
test "$(tail -n 1 "$validation_fixture")" = 'ROLLBACK;'
test "$(grep -c '^ROLLBACK;$' "$validation_fixture")" = 1
{ printf '%s\n' 'SET search_path TO public, extensions;'; sed '$s/^ROLLBACK;$/COMMIT;/' "$validation_fixture"; } |
  "${db[@]}" psql "${psql_args[@]}" -d "$source_db" > "$tap"
grep -Eq '^[[:space:]]*1\.\.[1-9][0-9]*' "$tap"
if grep -Eq '^[[:space:]]*(not ok|Bail out!)' "$tap"; then
  echo 'Synthetic validation fixture failed; refusing to run restore rehearsal.' >&2
  exit 1
fi
# Persist the custom matrix and selected starter packs for actual restore parity.
registry_fixture=supabase/tests/archive_matrix_registry.test.sql
test "$(head -n 1 "$registry_fixture")" = 'BEGIN;'
test "$(tail -n 1 "$registry_fixture")" = 'ROLLBACK;'
test "$(grep -c '^ROLLBACK;$' "$registry_fixture")" = 1
{ printf '%s\n' 'SET search_path TO public, extensions;'; sed '$s/^ROLLBACK;$/COMMIT;/' "$registry_fixture"; } |
  "${db[@]}" psql "${psql_args[@]}" -d "$source_db" > "$tap"
grep -Eq '^[[:space:]]*1\.\.[1-9][0-9]*' "$tap"
if grep -Eq '^[[:space:]]*(not ok|Bail out!)' "$tap"; then
  echo 'Synthetic matrix archive fixture failed; refusing to run restore rehearsal.' >&2
  exit 1
fi
# Preserve the actual QA-recorded spike chain in the isolated source before backup.
qc_fixture=supabase/tests/configured_qc_approval.test.sql
test "$(head -n 1 "$qc_fixture")" = 'BEGIN;'
test "$(tail -n 1 "$qc_fixture")" = 'ROLLBACK;'
test "$(grep -c '^ROLLBACK;$' "$qc_fixture")" = 1
{ printf '%s\n' 'SET search_path TO public, extensions;'; sed '$s/^ROLLBACK;$/COMMIT;/' "$qc_fixture"; } |
  "${db[@]}" psql "${psql_args[@]}" -d "$source_db" > "$tap"
grep -Eq '^[[:space:]]*1\.\.[1-9][0-9]*' "$tap"
if grep -Eq '^[[:space:]]*(not ok|Bail out!)' "$tap"; then
  echo 'Synthetic QC assessment fixture failed; refusing to run restore rehearsal.' >&2
  exit 1
fi
if [ "$edge" = 1 ]; then
  # The helper fails closed: no dump/restore on incomplete HTTP evidence.
  scoped_fixture=supabase/tests/scoped_project_reports.test.sql
  scoped_marker='-- Keep the approved open-project fixture for real edge and restore verification.'
  test "$(grep -Fxc -- "$scoped_marker" "$scoped_fixture")" = 1
  {
    printf '%s\n' 'SET search_path TO public, extensions;'
    awk -v marker="$scoped_marker" '$0==marker{exit}{print}' "$scoped_fixture"
    printf '%s\n' 'SELECT * FROM finish();' 'COMMIT;'
  } | "${db[@]}" psql "${psql_args[@]}" -d "$source_db" > "$tap"
  grep -Eq '^[[:space:]]*1\.\.[1-9][0-9]*' "$tap"
  if grep -Eq '^[[:space:]]*(not ok|Bail out!)' "$tap"; then
    echo 'Scoped report fixture failed; refusing to run restore rehearsal.' >&2
    exit 1
  fi
  bash scripts/ci-local-certificate-edge.sh
fi
read_evidence() {
  local analytical validation pilot registry scoped qc loq
  analytical=$("${db[@]}" psql "${psql_args[@]}" -d "$1" < scripts/ci-local-restore-evidence.sql) || return 1
  test -n "$analytical" || { echo "Missing required analytical restore evidence in database $1" >&2; return 1; }
  validation=$("${db[@]}" psql "${psql_args[@]}" -d "$1" < scripts/ci-local-restore-validation.sql) || return 1
  test -n "$validation" || { echo "Missing required validation restore evidence in database $1" >&2; return 1; }
  registry=$("${db[@]}" psql "${psql_args[@]}" -d "$1" < scripts/ci-local-restore-matrix-registry.sql) || return 1
  test -n "$registry" || { echo "Missing required registry restore evidence in database $1" >&2; return 1; }
  qc=$("${db[@]}" psql "${psql_args[@]}" -d "$1" < scripts/ci-local-restore-qc.sql) || return 1
  test -n "$qc" || { echo "Missing required qc restore evidence in database $1" >&2; return 1; }
  printf '%s\n%s\n%s\n%s\n' "$analytical" "$validation" "$registry" "$qc"
  if [ "$edge" = 1 ]; then
    pilot=$("${db[@]}" psql "${psql_args[@]}" -d "$1" < scripts/ci-local-restore-three-department.sql) || return 1
    test -n "$pilot" || { echo "Missing required pilot restore evidence in database $1" >&2; return 1; }
    printf '%s\n' "$pilot"
    scoped=$("${db[@]}" psql "${psql_args[@]}" -d "$1" -c "SELECT id,report_number,manifest,encode(pg_catalog.sha256(pdf_bytes),'hex') FROM public.scoped_project_reports WHERE id='f6300000-0000-4000-8000-000000000025'") || return 1
    test -n "$scoped" || { echo "Missing required scoped restore evidence in database $1" >&2; return 1; }
    printf '%s\n' "$scoped"
    loq=$("${db[@]}" psql "${psql_args[@]}" -d "$1" < scripts/ci-local-restore-qualified-loq.sql) || return 1
    test -n "$loq" || return 1
    printf '%s\n' "$loq"
  fi
}
source_evidence=$(read_evidence "$source_db")
test -n "$source_evidence"
"${db[@]}" pg_dump "${connection[@]}" --format=custom --dbname="$source_db" > "$tmp"
test -s "$tmp"
"${db[@]}" createdb "${connection[@]}" -T template0 "$restore_db"
created=true
"${db[@]}" pg_restore "${connection[@]}" --exit-on-error --no-owner --no-privileges --dbname="$restore_db" < "$tmp"
restore_evidence=$(read_evidence "$restore_db")
test -n "$restore_evidence"
test "$source_evidence" = "$restore_evidence" || { echo "Source and restored evidence differ; refusing restore verification" >&2; exit 1; }
# On success, prove cleanup rather than relying on an unverified EXIT trap.
"${db[@]}" dropdb "${connection[@]}" "$restore_db"
created=false
test "$("${db[@]}" psql "${psql_args[@]}" -d "$source_db" -c "SELECT count(*) FROM pg_database WHERE datname='lablogic_ci_restore'")" = 0
rm -f "$tmp" "$tap"
trap - EXIT
if [ "$edge" = 1 ]; then
  echo 'Local logical restore: released synthetic project, approvals, provenance and actual original and amended edge-issued PDF bytes/manifests matched; scratch database removed.'
  echo 'Three-department certificate, exact issued PDF bytes, approved values, and separated role evidence matched.'
  echo 'Qualified and conservative below-LOQ certificate, exact original values, approved policy and stored PDF bytes matched.'
else
  echo 'Local logical restore: released synthetic project, current and historical analytical approvals, calculation provenance and exact stored synthetic certificate PDF bytes/manifest matched; scratch database removed.'
fi
echo 'Tenant matrix registry and installed starter-pack identities and timestamps matched.'
echo 'Recorded validation flags, accountable acknowledgement and audit history matched.'
echo 'QC assessment history and exact recorded source revision tokens matched.'
echo 'Hosted backup scheduling, ownership/grants and external object storage binary recovery remain unverified.'

