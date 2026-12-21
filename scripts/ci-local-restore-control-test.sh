#!/usr/bin/env bash
# Pure shell control-flow regression; does not start Docker or access a DB.
set -euo pipefail
base=$(cd "$(dirname "$0")/.." && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/scripts" "$root/supabase/tests" "$root/bin"
cp "$base/scripts/ci-local-restore.sh" "$base/scripts/ci-local-restore-evidence.sql" "$base/scripts/ci-local-restore-validation.sql" "$base/scripts/ci-local-restore-three-department.sql" "$base/scripts/ci-local-restore-matrix-registry.sql" "$base/scripts/ci-local-restore-qc.sql" "$base/scripts/ci-local-restore-qualified-loq.sql" "$root/scripts/"
printf 'project_id = "synthetic"\n' > "$root/supabase/config.toml"
printf 'BEGIN;\nSELECT 1;\nROLLBACK;\n' > "$root/supabase/tests/calculated_hardness.test.sql"
printf 'BEGIN;\n-- validation fixture\nSELECT 1;\nROLLBACK;\n' > "$root/supabase/tests/recorded_validation_acknowledgement.test.sql"
printf 'BEGIN;\n-- registry fixture\nSELECT 1;\nROLLBACK;\n' > "$root/supabase/tests/archive_matrix_registry.test.sql"
printf 'BEGIN;\n-- QC fixture\nSELECT 1;\nROLLBACK;\n' > "$root/supabase/tests/configured_qc_approval.test.sql"
cat > "$root/bin/docker" <<'MOCK'
#!/usr/bin/env bash
set -eu
if [ "$1" = inspect ]; then echo true; exit; fi
[[ "$1" = exec && "$2" = -i && "$3" = supabase_db_synthetic && "$4" = sh && "$5" = -c && "$6" == *POSTGRES_PASSWORD* && "$7" = sh ]]
shift 7
cmd=$1; shift
printf '%s\n' "$cmd $*" >> "$MOCK_LOG"
[[ " $* " == *' -w '* && " $* " == *' -h /var/run/postgresql '* && " $* " == *' -U supabase_admin '* ]]
case "$cmd" in
  psql)
    if [[ " $* " == *' -c '* ]]; then
      if [[ "$*" == *pg_database* ]]; then echo 0
      elif [[ "$*" == *'FROM public.scoped_project_reports'* ]]; then
        if [[ "$MOCK_CASE" = scopedsourceempty && "$*" != *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = scopedrestoreempty && "$*" == *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = scopedmismatch && "$*" == *lablogic_ci_restore* ]]; then echo 'altered scoped report evidence'; else echo 'nonzero scoped report evidence'; fi
      else
        [ "$MOCK_CASE" != auth ] || exit 2
        echo 1
      fi
    else
      sql=$(cat)
      if [[ "$sql" == *'COMMIT;'* ]]; then
        echo '1..1'; if [[ "$MOCK_CASE" = tap || ( "$MOCK_CASE" = validationtap && "$sql" == *'-- validation fixture'* ) || ( "$MOCK_CASE" = registrytap && "$sql" == *'-- registry fixture'* ) || ( "$MOCK_CASE" = scopedtap && "$sql" == *'-- scoped fixture'* ) || ( "$MOCK_CASE" = qctap && "$sql" == *'-- QC fixture'* ) ]]; then echo 'not ok 1 - failure'; else echo 'ok 1 - pass'; fi
      elif [[ "$sql" == *'CI-only: require nonempty evidence from the actual issued qualified-LOQ fixture.'* ]]; then
        if [[ "$MOCK_CASE" = loqsourceempty && "$*" != *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = loqrestoreempty && "$*" == *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = loqmismatch && "$*" == *lablogic_ci_restore* ]]; then echo 'altered LOQ evidence'; else echo 'nonzero LOQ evidence'; fi
      elif [[ "$sql" == *'CI-only nonzero evidence for recorded QC assessment history'* ]]; then
        if [[ "$MOCK_CASE" = qcsourceempty && "$*" != *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = qcrestoreempty && "$*" == *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = qcmismatch && "$*" == *lablogic_ci_restore* ]]; then echo 'altered QC evidence'; else echo 'nonzero QC evidence'; fi
      elif [[ "$sql" == *'CI-only nonzero evidence for restored custom matrix and installed industry packs'* ]]; then
        if [[ "$MOCK_CASE" = registrysourceempty && "$*" != *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = registryrestoreempty && "$*" == *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = registrymismatch && "$*" == *lablogic_ci_restore* ]]; then echo 'altered registry evidence'; else echo 'nonzero registry evidence'; fi
      elif [[ "$sql" == *'CI-only nonzero evidence for the separately committed validation fixture'* ]]; then
        if [[ "$MOCK_CASE" = validationsourceempty && "$*" != *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = validationrestoreempty && "$*" == *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = validationmismatch && "$*" == *lablogic_ci_restore* ]]; then echo 'different validation evidence'; else echo 'nonzero validation evidence'; fi
      elif [[ "$sql" == *'CI-only nonzero evidence for the three-department issued certificate'* ]]; then
        if [[ "$MOCK_CASE" = pilotsourceempty && "$*" != *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = pilotrestoreempty && "$*" == *lablogic_ci_restore* ]]; then exit 0; fi
        if [[ "$MOCK_CASE" = pilotmismatch && "$*" == *lablogic_ci_restore* ]]; then echo 'altered pilot evidence'; else echo 'nonzero pilot evidence'; fi
      elif [[ "$*" == *lablogic_ci_restore* && "$MOCK_CASE" = mismatch ]]; then echo 'different evidence'
      else echo 'nonzero evidence'; fi
    fi ;;
  pg_dump) echo 'synthetic archive' ;;
  createdb) : ;;
  pg_restore) cat >/dev/null; [ "$MOCK_CASE" != restore ] ;;
  dropdb) : ;;
  *) exit 99 ;;
esac
MOCK
chmod +x "$root/bin/docker"
cd "$root"
export PATH="$root/bin:$PATH" MOCK_LOG="$root/mock.log"
for case_name in success auth tap validationtap registrytap qctap validationsourceempty registrysourceempty qcsourceempty mismatch registryrestoreempty registrymismatch validationrestoreempty validationmismatch qcrestoreempty qcmismatch restore; do
  export MOCK_CASE="$case_name"; : > "$MOCK_LOG"
  if CI=true bash scripts/ci-local-restore.sh > "$root/output" 2>&1; then
    test "$case_name" = success
    grep -q 'scratch database removed' "$root/output"
    grep -q '^dropdb ' "$MOCK_LOG"
  else
    test "$case_name" != success
    if [[ "$case_name" = auth || "$case_name" = tap || "$case_name" = validationtap || "$case_name" = validationsourceempty || "$case_name" = registrytap || "$case_name" = registrysourceempty || "$case_name" = qctap || "$case_name" = qcsourceempty ]]; then
      if grep -Eq '^(pg_dump|createdb) ' "$MOCK_LOG"; then
        echo 'Unexpected dump or database creation after a failed prerequisite' >&2
        exit 1
      fi
    else
      grep -q '^dropdb ' "$MOCK_LOG"
    fi
  fi
  echo "PASS: $case_name"
done
: > "$MOCK_LOG"
if CI=false bash scripts/ci-local-restore.sh; then exit 1; fi
test ! -s "$MOCK_LOG"
echo 'PASS: non-CI execution refused'

# The integrated edge mode must stop before dumping when its prerequisite
# fails. Exercise the branch without a database or actual HTTP requests.
printf 'BEGIN;\nSELECT 1;\n-- Certificate source must select only the final approval revision and preserve measured hardness.\nSELECT 2;\nROLLBACK;\n' > "$root/supabase/tests/calculated_hardness.test.sql"
printf 'BEGIN;\n-- scoped fixture\nSELECT 1;\n-- Keep the approved open-project fixture for real edge and restore verification.\nSELECT 2;\nROLLBACK;\n' > "$root/supabase/tests/scoped_project_reports.test.sql"
cat > "$root/scripts/ci-local-certificate-edge.sh" <<'MOCK_EDGE'
#!/usr/bin/env bash
set -eu
echo edge >> "$MOCK_LOG"
test "$MOCK_CASE" != edgefail
MOCK_EDGE
for case_name in success scopedtap edgefail pilotsourceempty pilotrestoreempty pilotmismatch scopedsourceempty scopedrestoreempty scopedmismatch loqsourceempty loqrestoreempty loqmismatch; do
  export MOCK_CASE="$case_name"; : > "$MOCK_LOG"
  if CI=true CI_CERTIFICATE_EDGE=1 bash scripts/ci-local-restore.sh > "$root/output" 2>&1; then
    test "$case_name" = success
    grep -Fq 'actual original and amended edge-issued PDF bytes/manifests matched' "$root/output"
    grep -Fq 'Three-department certificate, exact issued PDF bytes' "$root/output"
    grep -Fq 'Qualified and conservative below-LOQ certificate' "$root/output"
    test "$(grep -c '^edge$' "$MOCK_LOG")" = 1
    grep -q '^pg_dump ' "$MOCK_LOG"
  else
    test "$case_name" != success
    if [[ "$case_name" = scopedtap ]]; then
      if grep -q '^edge$' "$MOCK_LOG"; then
        echo 'Unexpected edge issuance after a failed scoped fixture' >&2
        exit 1
      fi
    else
      grep -q '^edge$' "$MOCK_LOG"
    fi
    if [[ "$case_name" = scopedtap || "$case_name" = edgefail || "$case_name" = pilotsourceempty || "$case_name" = scopedsourceempty || "$case_name" = loqsourceempty ]]; then
      if grep -Eq '^(pg_dump|createdb) ' "$MOCK_LOG"; then exit 1; fi
    else
      grep -q '^pg_restore ' "$MOCK_LOG"
      grep -q '^dropdb ' "$MOCK_LOG"
    fi
  fi
  echo "PASS: edge mode $case_name"
done

