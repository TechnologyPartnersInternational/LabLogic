BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES
 ('fa120000-0000-4000-8000-000000000001','setup-admin@synthetic.test'),
 ('fa120000-0000-4000-8000-000000000002','setup-qa@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('fa120000-0000-4000-8000-000000000011','Setup A','setup-synthetic-a'),
 ('fa120000-0000-4000-8000-000000000012','Setup B','setup-synthetic-b');
UPDATE public.profiles SET organization_id='fa120000-0000-4000-8000-000000000011' WHERE id IN
 ('fa120000-0000-4000-8000-000000000001','fa120000-0000-4000-8000-000000000002');
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
 ('fa120000-0000-4000-8000-000000000001','admin','fa120000-0000-4000-8000-000000000011'),
 ('fa120000-0000-4000-8000-000000000002','qa_officer','fa120000-0000-4000-8000-000000000011');
INSERT INTO public.departments(id,name,slug,organization_id,is_active) VALUES
 ('fa120000-0000-4000-8000-000000000021','Existing inactive','synthetic-existing','fa120000-0000-4000-8000-000000000011',false),
 ('fa120000-0000-4000-8000-000000000022','Foreign department','synthetic-existing','fa120000-0000-4000-8000-000000000012',true);
INSERT INTO public.lab_settings(organization_id,setting_key,setting_value)
 VALUES('fa120000-0000-4000-8000-000000000011','lab_phone','Preserved synthetic phone')
 ON CONFLICT(organization_id,setting_key) DO UPDATE SET setting_value=excluded.setting_value;
SELECT ok(NOT has_function_privilege('anon','public.configure_existing_lab_workspace(uuid,uuid,text,jsonb,jsonb)','EXECUTE'),'Anonymous setup denied');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"fa120000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT throws_ok($$SELECT public.configure_existing_lab_workspace(auth.uid(),'fa120000-0000-4000-8000-000000000012','environmental','[]','{}')$$,'42501',NULL,'Foreign laboratory refused');
SELECT throws_ok($$SELECT public.configure_existing_lab_workspace('fa120000-0000-4000-8000-000000000002','fa120000-0000-4000-8000-000000000011','environmental','[]','{}')$$,'42501',NULL,'Stale actor refused');
SELECT throws_ok($$SELECT public.configure_existing_lab_workspace(auth.uid(),'fa120000-0000-4000-8000-000000000011','environmental','[{"name":"Invalid","slug":"synthetic-invalid","icon":"beaker","analyte_groups":[]}]','{}')$$,'23514',NULL,'Invalid groups refused');
SELECT throws_ok($$SELECT public.configure_existing_lab_workspace(auth.uid(),'fa120000-0000-4000-8000-000000000011','environmental','[{"name":"Invalid","slug":"synthetic-invalid","icon":"beaker","analyte_groups":[{"key":"k","label":"K"}]}]','{"lab_name":"Forbidden"}')$$,'23514',NULL,'Unrelated settings refused');
SELECT throws_ok($$SELECT public.configure_existing_lab_workspace(auth.uid(),'fa120000-0000-4000-8000-000000000011','not-a-pack','[{"name":"Rollback","slug":"synthetic-rollback","icon":"beaker","analyte_groups":[{"key":"k","label":"K"}]}]','{}')$$,'23514',NULL,'Failed pack rolls back preceding department insert');
SELECT is((SELECT count(*) FROM public.departments WHERE slug IN ('synthetic-invalid','synthetic-rollback')),0::bigint,'Failed transactions leave no new departments');
SELECT is(public.configure_existing_lab_workspace(auth.uid(),'fa120000-0000-4000-8000-000000000011','food_beverage',
 '[{"name":"Do not rename","slug":"synthetic-existing","icon":"beaker","analyte_groups":[{"key":"k","label":"K"}]},{"name":"Added synthetic","slug":"synthetic-added","icon":"beaker","analyte_groups":[{"key":"k","label":"K"}]}]',
 '{"lab_address":" Synthetic address "}') -> 'settings','{"lab_type":"food_beverage","lab_address":"Synthetic address"}'::jsonb,'Exact committed settings receipt');
SELECT is((SELECT name FROM public.departments WHERE id='fa120000-0000-4000-8000-000000000021'),'Existing inactive','Existing identity and display preserved');
SELECT is((SELECT is_active FROM public.departments WHERE id='fa120000-0000-4000-8000-000000000021'),false,'Existing inactive department remains inactive');
SELECT is((SELECT count(*) FROM public.departments WHERE slug='synthetic-added'),1::bigint,'Missing department added exactly once');
SELECT is((SELECT setting_value FROM public.lab_settings WHERE setting_key='lab_phone' AND organization_id='fa120000-0000-4000-8000-000000000011'),'Preserved synthetic phone','Omitted optional field preserved');
SELECT lives_ok($$SELECT public.configure_existing_lab_workspace(auth.uid(),'fa120000-0000-4000-8000-000000000011','food_beverage',
 '[{"name":"Added synthetic","slug":"synthetic-added","icon":"beaker","analyte_groups":[{"key":"k","label":"K"}]}]','{}')$$,'Repeat of additive request retains identity');
SELECT is((SELECT count(*) FROM public.departments WHERE slug='synthetic-added'),1::bigint,'Repeat does not duplicate departments');
SELECT is((SELECT setting_value FROM public.lab_settings WHERE setting_key='lab_address' AND organization_id='fa120000-0000-4000-8000-000000000011'),'Synthetic address','Omitted address not overwritten');
SET LOCAL "request.jwt.claims" TO '{"sub":"fa120000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.configure_existing_lab_workspace(auth.uid(),'fa120000-0000-4000-8000-000000000011','environmental','[]','{}')$$,'42501',NULL,'QA without admin role refused');
RESET ROLE;
SELECT is((SELECT name FROM public.departments WHERE id='fa120000-0000-4000-8000-000000000022'),'Foreign department','Other laboratory unchanged');
SELECT * FROM finish();
ROLLBACK;
