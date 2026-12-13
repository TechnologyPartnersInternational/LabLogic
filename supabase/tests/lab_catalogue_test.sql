BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(29);

INSERT INTO auth.users (id, email) VALUES
  ('d0000000-0000-0000-0000-00000000000a', 'admin-a@catalogue.test'),
  ('d0000000-0000-0000-0000-00000000000b', 'admin-b@catalogue.test');

INSERT INTO public.methods (id, code, name, organization) VALUES
  ('d1000000-0000-0000-0000-000000000001', 'TPL-PH', 'Template pH method', 'APHA');
INSERT INTO public.parameters (id, name, abbreviation, lab_section, analyte_group) VALUES
  ('d1000000-0000-0000-0000-000000000002', 'Template pH', 'TPH', 'wet_chemistry', 'Physico-Chemical');
INSERT INTO public.parameter_configs (id, parameter_id, matrix, method_id, canonical_unit, mdl, loq) VALUES
  ('d1000000-0000-0000-0000-000000000003', 'd1000000-0000-0000-0000-000000000002', 'water',
   'd1000000-0000-0000-0000-000000000001', 'pH units', 0.1, 0.5);
INSERT INTO public.validation_rule_configs (rule_id, rule_name, category) VALUES
  ('catalogue_template_rule', 'Template rule', 'test');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
SELECT lives_ok(
  $$ SELECT public.register_organization('d0000000-0000-0000-0000-00000000000a', 'Catalogue Lab A', 'catalogue-a') $$,
  'Lab A registers'
);
SELECT set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
SELECT lives_ok(
  $$ SELECT public.register_organization('d0000000-0000-0000-0000-00000000000b', 'Catalogue Lab B', 'catalogue-b') $$,
  'Lab B registers'
);
RESET ROLE;
-- RESET ROLE does not clear the transaction-local request JWT. The next
-- fixture inserts are offline seeds for both laboratories, not Lab B requests.
SELECT set_config('request.jwt.claims', '{}', true);

SELECT is(
  (SELECT count(*) FROM public.methods
   WHERE code = 'TPL-PH' AND organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
  1::bigint,
  'TEN-07: a new laboratory gets its own copy of the starter methods'
);
SELECT is(
  (SELECT count(*) FROM public.parameters
   WHERE name = 'Template pH' AND organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
  1::bigint,
  'TEN-07: a new laboratory gets its own copy of the starter parameters'
);
SELECT is(
  (SELECT count(*) FROM public.parameter_configs c
   JOIN public.parameters p ON p.id = c.parameter_id
   JOIN public.methods m ON m.id = c.method_id
   WHERE c.organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')
     AND p.organization_id = c.organization_id AND p.name = 'Template pH'
     AND m.organization_id = c.organization_id AND m.code = 'TPL-PH'
     AND c.matrix = 'water' AND c.mdl = 0.1 AND c.loq = 0.5),
  1::bigint,
  'TEN-07: a new laboratory gets its own starter configs on its own parameter and method'
);
SELECT is_empty(
  $$ SELECT c.id FROM public.parameter_configs c
     JOIN public.parameters p ON p.id = c.parameter_id
     JOIN public.methods m ON m.id = c.method_id
     WHERE c.organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')
       AND (p.organization_id IS DISTINCT FROM c.organization_id OR m.organization_id IS DISTINCT FROM c.organization_id) $$,
  'TEN-07: no starter config of a new laboratory points outside the laboratory'
);
SELECT is_empty(
  $$ SELECT rule_id FROM public.validation_rule_configs WHERE organization_id IS NULL
     EXCEPT
     SELECT rule_id FROM public.validation_rule_configs
     WHERE organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a') $$,
  'TEN-07: a new laboratory gets its own copy of every starter validation rule'
);
SELECT is(
  (SELECT count(*) FROM public.lab_settings
   WHERE organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
  0::bigint,
  'Another laboratory''s settings are not copied into a new laboratory'
);

DO $$
BEGIN
  PERFORM public.copy_starter_set((SELECT id FROM public.organizations WHERE slug = 'catalogue-a'));
  PERFORM public.copy_starter_set((SELECT id FROM public.organizations WHERE slug = 'catalogue-a'));
END $$;

SELECT is(
  ARRAY[
    (SELECT count(*) FROM public.methods WHERE organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
    (SELECT count(*) FROM public.parameters WHERE organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
    (SELECT count(*) FROM public.parameter_configs WHERE organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
    (SELECT count(*) FROM public.validation_rule_configs WHERE organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a'))
  ],
  ARRAY[
    (SELECT count(*) FROM public.methods WHERE organization_id IS NULL),
    (SELECT count(*) FROM public.parameters WHERE organization_id IS NULL),
    (SELECT count(*) FROM public.parameter_configs WHERE organization_id IS NULL),
    (SELECT count(*) FROM public.validation_rule_configs WHERE organization_id IS NULL)
  ],
  'Running copy_starter_set again adds nothing'
);

SELECT ok(
  NOT has_function_privilege('anon', 'public.copy_starter_set(uuid)', 'EXECUTE'),
  'Signed-out callers cannot run copy_starter_set'
);
SELECT ok(
  NOT has_function_privilege('authenticated', 'public.copy_starter_set(uuid)', 'EXECUTE'),
  'Signed-in users cannot run copy_starter_set'
);

INSERT INTO public.clients (id, name, organization_id) VALUES
  ('d2000000-0000-0000-0000-00000000000a', 'Client A', (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
  ('d2000000-0000-0000-0000-00000000000b', 'Client B', (SELECT id FROM public.organizations WHERE slug = 'catalogue-b'));
INSERT INTO public.methods (code, name, organization, organization_id) VALUES
  ('M-SAME', 'Lab A method', 'EPA', (SELECT id FROM public.organizations WHERE slug = 'catalogue-a'));
INSERT INTO public.projects (code, title, client_id, organization_id) VALUES
  ('P-SAME', 'Lab A project', 'd2000000-0000-0000-0000-00000000000a', (SELECT id FROM public.organizations WHERE slug = 'catalogue-a'));
INSERT INTO public.departments (name, slug, organization_id) VALUES
  ('Wet Chemistry', 'wet-chemistry', (SELECT id FROM public.organizations WHERE slug = 'catalogue-a'));
INSERT INTO public.lab_settings (setting_key, setting_value, organization_id) VALUES
  ('lab_type', 'environmental', (SELECT id FROM public.organizations WHERE slug = 'catalogue-a'));
INSERT INTO public.validation_rule_configs (rule_id, rule_name, category, organization_id) VALUES
  ('same_rule', 'Lab A rule', 'test', (SELECT id FROM public.organizations WHERE slug = 'catalogue-a'));

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
SELECT throws_ok(
  $$ SELECT public.copy_starter_set((SELECT public.get_my_org_id())) $$,
  '42501', 'permission denied for function copy_starter_set',
  'A laboratory admin cannot run copy_starter_set'
);

SELECT set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
SELECT lives_ok(
  $$ INSERT INTO public.methods (code, name, organization) VALUES ('M-SAME', 'Lab B method', 'AOAC') $$,
  'TEN-06: Lab B can use a method code Lab A already uses'
);
SELECT lives_ok(
  $$ INSERT INTO public.projects (code, title, client_id) VALUES ('P-SAME', 'Lab B project', 'd2000000-0000-0000-0000-00000000000b') $$,
  'TEN-06: Lab B can use a project code Lab A already uses'
);
SELECT lives_ok(
  $$ INSERT INTO public.departments (name, slug) VALUES ('Wet Chemistry', 'wet-chemistry') $$,
  'TEN-06: Lab B can use a department name Lab A already uses'
);
SELECT lives_ok(
  $$ INSERT INTO public.lab_settings (setting_key, setting_value) VALUES ('lab_type', 'mining') $$,
  'TEN-06: Lab B can save a setting Lab A already has'
);
SELECT lives_ok(
  $$ INSERT INTO public.validation_rule_configs (rule_id, rule_name, category) VALUES ('same_rule', 'Lab B rule', 'test') $$,
  'TEN-06: Lab B can save a rule Lab A already has'
);

SELECT throws_ok(
  $$ INSERT INTO public.methods (code, name, organization) VALUES ('M-SAME', 'Second Lab B method', 'EPA') $$,
  '23505', NULL, 'A method code cannot be used twice within one laboratory'
);
SELECT throws_ok(
  $$ INSERT INTO public.projects (code, title, client_id) VALUES ('P-SAME', 'Second Lab B project', 'd2000000-0000-0000-0000-00000000000b') $$,
  '23505', NULL, 'A project code cannot be used twice within one laboratory'
);
SELECT throws_ok(
  $$ INSERT INTO public.departments (name, slug) VALUES ('Wet Chemistry', 'wet-chemistry') $$,
  '23505', NULL, 'A department cannot be added twice within one laboratory'
);
SELECT throws_ok(
  $$ INSERT INTO public.lab_settings (setting_key, setting_value) VALUES ('lab_type', 'food') $$,
  '23505', NULL, 'A setting cannot be saved twice within one laboratory'
);
SELECT throws_ok(
  $$ INSERT INTO public.validation_rule_configs (rule_id, rule_name, category) VALUES ('same_rule', 'Second Lab B rule', 'test') $$,
  '23505', NULL, 'A rule cannot be saved twice within one laboratory'
);

SELECT is_empty(
  $$ SELECT id FROM public.methods WHERE organization_id IS NULL
     UNION ALL SELECT id FROM public.parameters WHERE organization_id IS NULL
     UNION ALL SELECT id FROM public.parameter_configs WHERE organization_id IS NULL
     UNION ALL SELECT id FROM public.validation_rule_configs WHERE organization_id IS NULL $$,
  'TEN-07: a laboratory member cannot read the starter rows'
);
SELECT is_empty(
  $$ UPDATE public.methods SET name = 'Changed by Lab B' WHERE id = 'd1000000-0000-0000-0000-000000000001' RETURNING id $$,
  'TEN-07: a laboratory admin cannot change a starter method'
);
SELECT isnt_empty(
  $$ UPDATE public.methods SET name = 'Lab B pH method' WHERE code = 'TPL-PH' RETURNING id $$,
  'Lab B can change its own copy of a starter method'
);
SELECT isnt_empty(
  $$ UPDATE public.parameter_configs c SET mdl = 0.2, loq = 0.8
     FROM public.parameters p
     WHERE p.id = c.parameter_id AND p.name = 'Template pH' RETURNING c.id $$,
  'Lab B can change the limits of its own copy of a starter config'
);
RESET ROLE;

SELECT is(
  (SELECT name FROM public.methods
   WHERE code = 'TPL-PH' AND organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
  'Template pH method',
  'TEN-07: editing a method in Lab B leaves Lab A''s method unchanged'
);
SELECT is(
  (SELECT ARRAY[c.mdl, c.loq] FROM public.parameter_configs c
   JOIN public.parameters p ON p.id = c.parameter_id
   WHERE p.name = 'Template pH' AND c.organization_id = (SELECT id FROM public.organizations WHERE slug = 'catalogue-a')),
  ARRAY[0.1, 0.5]::numeric[],
  'TEN-07: editing config limits in Lab B leaves Lab A''s limits unchanged'
);
SELECT ok(
  (SELECT name FROM public.methods WHERE id = 'd1000000-0000-0000-0000-000000000001') = 'Template pH method'
  AND (SELECT mdl FROM public.parameter_configs WHERE id = 'd1000000-0000-0000-0000-000000000003') = 0.1,
  'TEN-07: editing in Lab B leaves the starter rows unchanged'
);

SELECT * FROM finish();
ROLLBACK;
