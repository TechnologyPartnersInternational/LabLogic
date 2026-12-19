BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(17);
INSERT INTO auth.users(id,email) VALUES ('f9810000-0000-4000-8000-000000000001','department-catalogue@test.invalid');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f9810000-0000-4000-8000-000000000011','Department Catalogue A','department-catalogue-a'),
 ('f9810000-0000-4000-8000-000000000012','Department Catalogue B','department-catalogue-b');
UPDATE public.profiles SET organization_id='f9810000-0000-4000-8000-000000000011' WHERE id='f9810000-0000-4000-8000-000000000001';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f9810000-0000-4000-8000-000000000001','admin','f9810000-0000-4000-8000-000000000011');
INSERT INTO public.departments(id,name,slug,organization_id,is_active) VALUES
 ('f9810000-0000-4000-8000-000000000021','Custom active','custom-active','f9810000-0000-4000-8000-000000000011',true),
 ('f9810000-0000-4000-8000-000000000022','Custom inactive','custom-inactive','f9810000-0000-4000-8000-000000000011',false),
 ('f9810000-0000-4000-8000-000000000023','Custom foreign','custom-foreign','f9810000-0000-4000-8000-000000000012',true);
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f9810000-0000-4000-8000-000000000031','SYN-DEP','Synthetic department method','Internal','f9810000-0000-4000-8000-000000000011');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f9810000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT lives_ok($$ SELECT public.create_parameter_with_matrices('f9810000-0000-4000-8000-000000000001','f9810000-0000-4000-8000-000000000011',
 '{"name":"Custom active test","abbreviation":"CT0","lab_section":"instrumentation","department_id":"f9810000-0000-4000-8000-000000000021","analyte_group":"Test","result_type":"numeric"}',
 '[{"matrix":"surface_water","method_id":"f9810000-0000-4000-8000-000000000031","canonical_unit":"mg/L","mdl":0.1,"loq":0.2,"decimal_places":2,"report_below_mdl_as":"<MDL"}]') $$,'Atomic creation for an active custom department');
SELECT throws_ok($$ SELECT public.create_parameter_with_matrices('f9810000-0000-4000-8000-000000000001','f9810000-0000-4000-8000-000000000011',
 '{"name":"Custom inactive test","abbreviation":"CT1","lab_section":"instrumentation","department_id":"f9810000-0000-4000-8000-000000000022","analyte_group":"Test","result_type":"numeric"}',
 '[{"matrix":"surface_water","method_id":"f9810000-0000-4000-8000-000000000031","canonical_unit":"mg/L","mdl":0.1,"loq":0.2,"decimal_places":2,"report_below_mdl_as":"<MDL"}]') $$,'23514',NULL,'Inactive department rejected');
SELECT throws_ok($$ SELECT public.create_parameter_with_matrices('f9810000-0000-4000-8000-000000000001','f9810000-0000-4000-8000-000000000011',
 '{"name":"Custom foreign test","abbreviation":"CT2","lab_section":"instrumentation","department_id":"f9810000-0000-4000-8000-000000000023","analyte_group":"Test","result_type":"numeric"}',
 '[{"matrix":"surface_water","method_id":"f9810000-0000-4000-8000-000000000031","canonical_unit":"mg/L","mdl":0.1,"loq":0.2,"decimal_places":2,"report_below_mdl_as":"<MDL"}]') $$,'23514',NULL,'Foreign department rejected');
SELECT is((SELECT department_id FROM public.parameters WHERE name='Custom active test'),'f9810000-0000-4000-8000-000000000021'::uuid,'Exact explicit department persisted');
SELECT is((SELECT lab_section::text FROM public.parameters WHERE name='Custom active test'),'wet_chemistry','Legacy marker is server-derived for custom department');
SELECT is((SELECT count(*) FROM public.parameters WHERE name IN ('Custom inactive test','Custom foreign test')),0::bigint,'Rejected RPCs created no parameter');
SELECT is((SELECT count(*) FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id WHERE p.name='Custom active test' AND c.matrix='surface_water'),1::bigint,'Exact matrix assigned atomically');
SELECT throws_ok($$ INSERT INTO public.parameters(name,abbreviation,lab_section,analyte_group,department_id,organization_id)
 VALUES('Direct foreign','DF','wet_chemistry','Test','f9810000-0000-4000-8000-000000000023','f9810000-0000-4000-8000-000000000011') $$,'23514',NULL,'Direct foreign-department insert denied');
SELECT throws_ok($$ UPDATE public.parameters SET department_id=NULL WHERE name='Custom active test' $$,'23514',NULL,'Direct removal of explicit department denied');
SELECT throws_ok($$ UPDATE public.parameters SET lab_section='instrumentation' WHERE name='Custom active test' $$,'23514',NULL,'Direct legacy access identity change denied');
SELECT lives_ok($$ UPDATE public.parameters SET abbreviation='CT-UPDATED' WHERE name='Custom active test' $$,'Non-identity metadata remains editable');
SELECT throws_ok($$ DELETE FROM public.parameters WHERE name='Custom active test' $$,'23503',NULL,'Configured parameter cannot be deleted');
SELECT throws_ok($$ DELETE FROM public.methods WHERE id='f9810000-0000-4000-8000-000000000031' $$,'23503',NULL,'Referenced method cannot be deleted');
SELECT throws_ok($$ DELETE FROM public.departments WHERE id='f9810000-0000-4000-8000-000000000021' $$,'23503',NULL,'Assigned department cannot be hard deleted');
SELECT is((SELECT count(*) FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id WHERE p.name='Custom active test'),1::bigint,'Configuration remains after deletion attempts');
SELECT is((SELECT count(*) FROM public.methods WHERE id='f9810000-0000-4000-8000-000000000031'),1::bigint,'Method remains');
SELECT is((SELECT count(*) FROM public.departments WHERE id='f9810000-0000-4000-8000-000000000021'),1::bigint,'Department remains');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
