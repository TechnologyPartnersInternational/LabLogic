#!/usr/bin/env bash
# CI-only logical backup and restore rehearsal. No hosted connection.
set -euo pipefail
test "${CI:-}" = true
project_id=$(sed -n 's/^project_id = "\([a-zA-Z0-9_-]*\)"$/\1/p' supabase/config.toml)
test -n "$project_id"
container="supabase_db_$project_id"
test "$(docker inspect --format '{{.State.Running}}' "$container")" = true
# The source and destination are explicitly Unix sockets in the ephemeral
# Supabase container. Never use a database URL from the environment.
db=(docker exec -i "$container")
psql_args=(-X -h /var/run/postgresql -U supabase_admin -v ON_ERROR_STOP=1 -At)
source_db=postgres
restore_db=lablogic_ci_restore
test "$source_db" != "$restore_db"
tmp=$(mktemp)
chmod 600 "$tmp"
created=false
cleanup() {
  if [ "$created" = true ]; then
    "${db[@]}" dropdb -h /var/run/postgresql -U supabase_admin --if-exists "$restore_db" || true
  fi
  rm -f "$tmp"
}
trap cleanup EXIT
# Require the synthetic smoke-test lab before reading any source records.
check="SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory'"
test "$("${db[@]}" psql "${psql_args[@]}" -d "$source_db" -c "$check")" = 1
"${db[@]}" pg_dump -h /var/run/postgresql -U supabase_admin --format=custom --dbname="$source_db" > "$tmp"
test -s "$tmp"
"${db[@]}" createdb -h /var/run/postgresql -U supabase_admin -T template0 "$restore_db"
created=true
"${db[@]}" pg_restore -h /var/run/postgresql -U supabase_admin --exit-on-error --no-owner --no-privileges --dbname="$restore_db" < "$tmp"
# Compare synthetic registration evidence and representative public table counts.
evidence="SELECT jsonb_build_object('lab',o.id,'profile',p.id,'role',u.role,'departments',(SELECT count(*) FROM public.departments d WHERE d.organization_id=o.id),'settings',(SELECT count(*) FROM public.lab_settings s WHERE s.organization_id=o.id),'projects',(SELECT count(*) FROM public.projects j WHERE j.organization_id=o.id),'results',(SELECT count(*) FROM public.results r WHERE r.organization_id=o.id))::text FROM public.organizations o JOIN public.profiles p ON p.organization_id=o.id JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=o.id JOIN auth.users a ON a.id=p.id WHERE o.slug='ci-laboratory' AND a.email='ci-admin@lablogic.test' AND u.role='admin'"
source_evidence=$("${db[@]}" psql "${psql_args[@]}" -d "$source_db" -c "$evidence")
restore_evidence=$("${db[@]}" psql "${psql_args[@]}" -d "$restore_db" -c "$evidence")
test -n "$source_evidence"
test "$source_evidence" = "$restore_evidence"
test "$("${db[@]}" psql "${psql_args[@]}" -d "$restore_db" -c "$check")" = 1
echo 'Local logical restore: synthetic registration evidence matched. Hosted backup and ACL recovery remain unverified.'
