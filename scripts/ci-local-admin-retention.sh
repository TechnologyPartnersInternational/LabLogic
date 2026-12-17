#!/usr/bin/env bash
# Real concurrent removal against the disposable GitHub Actions Supabase.
# No remote DB URL or credentials accepted.
set -euo pipefail
set +x
test "${CI:-}" = true
test "${GITHUB_ACTIONS:-}" = true
project_id=$(sed -n 's/^project_id = "\([a-zA-Z0-9_-]*\)"$/\1/p' supabase/config.toml)
test -n "$project_id"
container="supabase_db_$project_id"
test "$(docker inspect --format '{{.State.Running}}' "$container")" = true
db=(docker exec -i "$container" sh -c 'set -eu; export PGPASSWORD="${POSTGRES_PASSWORD:?Local database password unavailable}"; exec "$@"' sh)
psql_args=(-X -w -h /var/run/postgresql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -At)
run_sql() { "${db[@]}" psql "${psql_args[@]}" "$@"; }
test "$(run_sql -c "SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory'")" = 1
work=$(mktemp -d)
pid=''
b_pid=''
cleanup() {
  if [ -n "$pid" ]; then wait "$pid" || true; fi
  if [ -n "$b_pid" ]; then wait "$b_pid" || true; fi
  rm -rf "$work"
}
trap cleanup EXIT
run_sql <<'SQL' >/dev/null
BEGIN;
INSERT INTO public.organizations(id,name,slug) VALUES ('f1610000-0000-4000-8000-000000000001','Synthetic concurrent role lab','ci-concurrent-role-lab');
INSERT INTO auth.users(id,email) VALUES
 ('f1610000-0000-4000-8000-000000000011','ci-concurrent-admin-a@lablogic.test'),
 ('f1610000-0000-4000-8000-000000000012','ci-concurrent-admin-b@lablogic.test');
UPDATE public.profiles SET organization_id='f1610000-0000-4000-8000-000000000001' WHERE id IN ('f1610000-0000-4000-8000-000000000011','f1610000-0000-4000-8000-000000000012');
INSERT INTO public.user_roles(id,user_id,role,organization_id) VALUES
 ('f1610000-0000-4000-8000-000000000021','f1610000-0000-4000-8000-000000000011','admin','f1610000-0000-4000-8000-000000000001'),
 ('f1610000-0000-4000-8000-000000000022','f1610000-0000-4000-8000-000000000012','admin','f1610000-0000-4000-8000-000000000001');
COMMIT;
SQL
# A removes its own assignment, holds its transaction, and only then commits.
# B must enter while A's change is uncommitted and fail after acquiring the lock.
run_sql >"$work/a.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-ci-admin-removal-a';
SET LOCAL statement_timeout='30s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f1610000-0000-4000-8000-000000000011","role":"authenticated"}';
DELETE FROM public.user_roles WHERE id='f1610000-0000-4000-8000-000000000021' RETURNING id;
SELECT pg_sleep(15);
COMMIT;
SQL
pid=$!
sleeping=false
for _ in $(seq 1 40); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-ci-admin-removal-a' AND wait_event='PgSleep'")" = 1 ]; then
    sleeping=true; break
  fi
  sleep 0.1
done
test "$sleeping" = true
run_sql >"$work/b.log" 2>&1 <<'SQL' &
\set VERBOSITY verbose
BEGIN;
SET LOCAL application_name='lablogic-ci-admin-removal-b';
SET LOCAL statement_timeout='30s';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f1610000-0000-4000-8000-000000000012","role":"authenticated"}';
DELETE FROM public.user_roles WHERE id='f1610000-0000-4000-8000-000000000022' RETURNING id;
COMMIT;
SQL
b_pid=$!
# Verify actual overlap and lock contention, not just two sequential deletions.
blocked=false
for _ in $(seq 1 40); do
  if [ "$(run_sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='lablogic-ci-admin-removal-b' AND wait_event_type='Lock' AND wait_event='advisory'")" = 1 ]; then
    blocked=true; break
  fi
  sleep 0.1
done
test "$blocked" = true
wait "$pid"
pid=''
set +e
wait "$b_pid"
b_status=$?
set -e
b_pid=''
test "$b_status" -ne 0
grep -Fq 'LL016' "$work/b.log"
grep -Fxq 'f1610000-0000-4000-8000-000000000021' "$work/a.log"
test "$(run_sql -c "SELECT ur.id FROM public.user_roles ur JOIN public.profiles p ON p.id=ur.user_id AND p.organization_id=ur.organization_id WHERE ur.organization_id='f1610000-0000-4000-8000-000000000001' AND ur.role='admin'")" = 'f1610000-0000-4000-8000-000000000022'
echo 'Two independent concurrent administrator removals: first committed, second rejected, one effective administrator retained.'
