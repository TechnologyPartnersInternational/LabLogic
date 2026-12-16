#!/usr/bin/env bash
# Replay the actual #57 migration against representative pre-upgrade labs.
# Use only the isolated local CI database; no data persists.
set -euo pipefail
set +x
test "${CI:-}" = true
project_id=$(sed -n 's/^project_id = "\([a-zA-Z0-9_-]*\)"$/\1/p' supabase/config.toml)
test -n "$project_id"
container="supabase_db_$project_id"
test "$(docker inspect --format '{{.State.Running}}' "$container")" = true
db=(docker exec -i "$container" sh -c 'set -eu; export PGPASSWORD="${POSTGRES_PASSWORD:?Local database password unavailable}"; exec "$@"' sh)
migration=supabase/migrations/20261213111000_hydroxide_preview_config.sql
assert_upgrade() {
  cat <<'SQL'
DO $body$
BEGIN
  IF (SELECT count(*) FROM public.calculation_rule_configs
      WHERE organization_id='f5700000-0000-4000-8000-000000000001') <> 2
     OR NOT EXISTS (SELECT FROM public.calculation_rule_configs
      WHERE organization_id='f5700000-0000-4000-8000-000000000001'
      AND rule_id='CALC_OH' AND rule_name='Hydroxide Alkalinity'
      AND category='alkalinity' AND enabled AND overrides='{}'::jsonb) THEN
    RAISE EXCEPTION '#57 failed to add one unapproved preview rule to initialized lab';
  END IF;
  IF NOT EXISTS (SELECT FROM public.calculation_rule_configs
      WHERE id='f5700000-0000-4000-8000-000000000011'
      AND organization_id='f5700000-0000-4000-8000-000000000001'
      AND rule_id='CALC_TH' AND NOT enabled
      AND overrides='{"persist_authorized":1}'::jsonb AND updated_at='2020-01-01') THEN
    RAISE EXCEPTION '#57 altered an existing calculation rule';
  END IF;
  IF (SELECT count(*) FROM public.calculation_rule_configs
      WHERE organization_id='f5700000-0000-4000-8000-000000000002') <> 1
     OR NOT EXISTS (SELECT FROM public.calculation_rule_configs
      WHERE id='f5700000-0000-4000-8000-000000000012'
      AND organization_id='f5700000-0000-4000-8000-000000000002'
      AND rule_id='CALC_OH' AND NOT enabled
      AND overrides='{"freshwater_method_approved":1,"carbonate_max_ph":9}'::jsonb
      AND updated_at='2020-01-01') THEN
    RAISE EXCEPTION '#57 overwrote the existing hydroxide settings';
  END IF;
  IF EXISTS (SELECT FROM public.calculation_rule_configs
      WHERE organization_id='f5700000-0000-4000-8000-000000000003') THEN
    RAISE EXCEPTION '#57 initialized an empty lab prematurely';
  END IF;
END;
$body$;
SQL
}
{
  cat <<'SQL'
BEGIN;
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f5700000-0000-4000-8000-000000000001','Pre-upgrade synthetic lab','ci-oh-backfill-a'),
 ('f5700000-0000-4000-8000-000000000002','Configured synthetic lab','ci-oh-backfill-b'),
 ('f5700000-0000-4000-8000-000000000003','Empty synthetic lab','ci-oh-backfill-c');
INSERT INTO public.calculation_rule_configs(id,organization_id,rule_id,rule_name,category,enabled,overrides,updated_at) VALUES
 ('f5700000-0000-4000-8000-000000000011','f5700000-0000-4000-8000-000000000001','CALC_TH','Total Hardness','water_quality',false,'{"persist_authorized":1}','2020-01-01'),
 ('f5700000-0000-4000-8000-000000000012','f5700000-0000-4000-8000-000000000002','CALC_OH','Hydroxide Alkalinity','alkalinity',false,'{"freshwater_method_approved":1,"carbonate_max_ph":9}','2020-01-01');
SQL
  cat "$migration"
  assert_upgrade
  # Running the exact file twice also proves additive idempotency.
  cat "$migration"
  assert_upgrade
  printf '%s\n' 'ROLLBACK;'
} | "${db[@]}" psql -X -w -h /var/run/postgresql -U supabase_admin -v ON_ERROR_STOP=1 -d postgres -At
echo 'Hydroxide migration: additive backfill, existing settings preservation and idempotency verified.'
