BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(36);
INSERT INTO auth.users(id,email) VALUES
 ('f9700000-0000-4000-8000-000000000001','legacy-catalogue@restore.test'),
 ('f9700000-0000-4000-8000-000000000002','other-catalogue@restore.test'),
 ('f9700000-0000-4000-8000-000000000003','supervisor-catalogue@restore.test'),
 ('f9700000-0000-4000-8000-000000000004','new-catalogue@restore.test');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f9700000-0000-4000-8000-000000000011','Existing laboratory','restore-existing'),
 ('f9700000-0000-4000-8000-000000000012','Other laboratory','restore-other');
UPDATE public.profiles SET organization_id='f9700000-0000-4000-8000-000000000011' WHERE id IN ('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000003');
UPDATE public.profiles SET organization_id='f9700000-0000-4000-8000-000000000012' WHERE id='f9700000-0000-4000-8000-000000000002';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
 ('f9700000-0000-4000-8000-000000000001','admin','f9700000-0000-4000-8000-000000000011'),
 ('f9700000-0000-4000-8000-000000000002','admin','f9700000-0000-4000-8000-000000000012'),
 ('f9700000-0000-4000-8000-000000000003','lab_supervisor','f9700000-0000-4000-8000-000000000011');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,organization_id) VALUES
 ('f9700000-0000-4000-8000-000000000021','Total Nitrogen','N','wet_chemistry','Nutrients','f9700000-0000-4000-8000-000000000011'),
 ('f9700000-0000-4000-8000-000000000022','pH','pH','wet_chemistry','Custom group','f9700000-0000-4000-8000-000000000011');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f9700000-0000-4000-8000-000000000031','CUSTOM-PH','Laboratory method','Internal','f9700000-0000-4000-8000-000000000011'),
 ('f9700000-0000-4000-8000-000000000032','OTHER-METHOD','Other laboratory method','Internal','f9700000-0000-4000-8000-000000000012');
INSERT INTO public.parameter_configs(id,parameter_id,method_id,matrix,canonical_unit,mdl,loq,organization_id) VALUES
 ('f9700000-0000-4000-8000-000000000041','f9700000-0000-4000-8000-000000000022','f9700000-0000-4000-8000-000000000031','surface_water','pH units',0.2,0.4,'f9700000-0000-4000-8000-000000000011');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f9700000-0000-4000-8000-000000000051','Fixture client','f9700000-0000-4000-8000-000000000011');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f9700000-0000-4000-8000-000000000052','RESTORE-TEST','Fixture project','f9700000-0000-4000-8000-000000000051','f9700000-0000-4000-8000-000000000011');
SELECT ok(NOT has_function_privilege('anon','public.restore_starter_catalogue(uuid,uuid)','EXECUTE') AND NOT has_function_privilege('authenticated','public.copy_starter_catalogue(uuid)','EXECUTE'),'Starter source is not callable directly');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f9700000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$ SELECT public.restore_starter_catalogue('f9700000-0000-4000-8000-000000000003','f9700000-0000-4000-8000-000000000011') $$,'42501',NULL,'Supervisor cannot restore an administrative catalogue');
SET LOCAL "request.jwt.claims" TO '{"sub":"f9700000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT throws_ok($$ SELECT public.restore_starter_catalogue('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000012') $$,'42501',NULL,'Admin cannot restore another laboratory');
SELECT lives_ok($$ SELECT public.restore_starter_catalogue('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000011') $$,'Existing laboratory can restore missing starter tests');
SELECT is((SELECT count(*) FROM public.parameter_configs WHERE matrix='surface_water'),50::bigint,'All 50 surface water tests including the preserved custom configuration');
SELECT is((SELECT count(DISTINCT matrix) FROM public.parameter_configs),4::bigint,'Shipped four matrices configured');
SELECT is((SELECT count(DISTINCT matrix) FROM public.starter_matrix_profiles),12::bigint,'All concrete environmental matrix references are visible');
SELECT is((SELECT count(*) FROM public.starter_matrix_profiles),664::bigint,'All expected environmental starter associations persisted');
SELECT is((SELECT reporting_unit FROM public.starter_matrix_profiles WHERE matrix='air' AND parameter_name='Total Hydrocarbon Content'),'ppmC','Air THC has its own gaseous reporting basis');
SELECT is((SELECT count(*) FROM public.starter_matrix_profiles WHERE matrix='air' AND parameter_name IN ('Lead','Cadmium','Chromium','Nickel','Vanadium','Mercury','Arsenic','Copper','Zinc','Iron','Manganese','Cobalt') AND reporting_unit='µg/m³'),12::bigint,'Air particulate metal profiles ship with appropriate mass per air volume units');
SELECT ok(EXISTS (SELECT 1 FROM public.parameters WHERE name='Particulate Matter (PM2.5)') AND EXISTS (SELECT 1 FROM public.methods WHERE code='EPA-TO-15A'),'Restoration imports new parameters and methods into the laboratory');
SELECT is((SELECT count(*) FROM public.parameter_configs WHERE matrix IN ('air','seawater','groundwater')),0::bigint,'Reference profiles do not create unvalidated active tests');
SELECT throws_ok($$ INSERT INTO public.starter_matrix_profiles(matrix,parameter_name,lab_section,method_code,reporting_unit,reporting_basis) VALUES ('air','fake','instrumentation','fake','mg/L','fake') $$,'42501',NULL,'Starter reference profiles cannot be mutated by laboratory admins');
SELECT throws_ok($$ INSERT INTO public.parameter_configs(parameter_id,method_id,matrix,canonical_unit,mdl,loq,organization_id) VALUES ((SELECT id FROM public.parameters WHERE name='Total Hydrocarbon Content'),(SELECT id FROM public.methods WHERE code='LAB-THC-FID'),'air','ppmC',0.1,0.2,'f9700000-0000-4000-8000-000000000011') $$,'23514',NULL,'Setup-only reference cannot be assigned as an analytical method');

SELECT is((SELECT count(*) FROM public.parameter_configs WHERE parameter_id='f9700000-0000-4000-8000-000000000022' AND matrix='surface_water'),1::bigint,'Existing method is not duplicated');
SELECT is((SELECT ARRAY[mdl,loq] FROM public.parameter_configs WHERE id='f9700000-0000-4000-8000-000000000041'),ARRAY[0.2,0.4]::numeric[],'Existing reporting limits preserved');
SELECT is((SELECT name FROM public.parameters WHERE id='f9700000-0000-4000-8000-000000000021'),'Total Nitrogen','Custom parameter retained');
SELECT is(public.restore_starter_catalogue('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000011'),'{"methods":0,"parameters":0,"configurations":0}'::jsonb,'Restoration is idempotent');
SELECT is(public.register_samples_with_tests('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000011','f9700000-0000-4000-8000-000000000052',
  '[{"project_id":"f9700000-0000-4000-8000-000000000052","sample_id":"RESTORE-TEST-001","field_id":"SW-001","matrix":"surface_water","collection_date":"2026-12-15"}]',
  ARRAY(SELECT c.id FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id WHERE c.matrix='surface_water' AND p.name='Nitrate')),1,'Restored surface water test is usable during sample registration');
SELECT is((SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.sample_id='RESTORE-TEST-001'),1::bigint,'Registration creates its matrix-specific test result');
SELECT lives_ok($$ SELECT public.create_parameter_with_matrices('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000011',
 '{"name":"Synthetic nutrient","abbreviation":"SN","lab_section":"wet_chemistry","analyte_group":"Nutrients","result_type":"numeric"}',
 '[{"matrix":"surface_water","method_id":"f9700000-0000-4000-8000-000000000031","canonical_unit":"mg/L","mdl":0.1,"loq":0.2,"decimal_places":2,"report_below_mdl_as":"<MDL"},{"matrix":"groundwater","method_id":"f9700000-0000-4000-8000-000000000031","canonical_unit":"mg/L","mdl":0.2,"loq":0.4,"decimal_places":2,"report_below_mdl_as":"<MDL"}]') $$,'Create a parameter and two matrix configurations atomically');
SELECT is((SELECT count(*) FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id WHERE p.name='Synthetic nutrient'),2::bigint,'Both matrices persisted');
SELECT throws_ok($$ SELECT public.create_parameter_with_matrices('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000011',
 '{"name":"Must roll back","abbreviation":"RB","lab_section":"wet_chemistry","analyte_group":"Nutrients","result_type":"numeric"}',
 '[{"matrix":"surface_water","method_id":"f9700000-0000-4000-8000-000000000031","canonical_unit":"mg/L","mdl":0.1,"loq":0.2,"decimal_places":2,"report_below_mdl_as":"<MDL"},{"matrix":"groundwater","method_id":"f9700000-0000-4000-8000-000000000032","canonical_unit":"mg/L","mdl":0.2,"loq":0.4,"decimal_places":2,"report_below_mdl_as":"<MDL"}]') $$,'23514',NULL,'Foreign method rejected even after first valid config');
SELECT is((SELECT count(*) FROM public.parameters WHERE name='Must roll back'),0::bigint,'No partial parameter persisted');
SELECT throws_ok($$ SELECT public.create_parameter_with_matrices('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000011','{}','[]') $$,'23514',NULL,'Empty matrix selection refused');
SELECT is(public.configure_starter_matrix_tests('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000011','seawater',jsonb_build_array(
  jsonb_build_object('parameter_id',(SELECT id FROM public.parameters WHERE name='Lead'),'method_id',(SELECT id FROM public.methods WHERE code='EPA-200.10'),'canonical_unit','µg/L','mdl',0.01,'loq',0.02,'decimal_places',2,'report_below_mdl_as','<MDL')
)),1,'Seawater-specific approved test can be configured');
SELECT is(public.register_samples_with_tests('f9700000-0000-4000-8000-000000000001','f9700000-0000-4000-8000-000000000011','f9700000-0000-4000-8000-000000000052',
  '[{"project_id":"f9700000-0000-4000-8000-000000000052","sample_id":"RESTORE-TEST-002","field_id":"SEA-001","matrix":"seawater","collection_date":"2026-12-15"}]',
  ARRAY(SELECT c.id FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id WHERE c.matrix='seawater' AND p.name='Lead')),1,'Seawater sample registration accepts its own test');
SELECT is((SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.matrix='seawater' AND s.sample_id='RESTORE-TEST-002'),1::bigint,'Seawater registration creates the matching result');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.parameter_configs WHERE organization_id='f9700000-0000-4000-8000-000000000012'),0::bigint,'Other laboratory unchanged');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f9700000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT lives_ok($$ SELECT public.register_organization('f9700000-0000-4000-8000-000000000004','New starter lab','restore-new') $$,'New laboratories still get the starter catalogue automatically');
SELECT is((SELECT count(*) FROM public.parameter_configs WHERE matrix='surface_water'),50::bigint,'Brand new laboratory has 50 Surface Water tests without manual setup');
SELECT ok(EXISTS (SELECT 1 FROM public.parameters WHERE name='Total Hydrocarbon Content') AND EXISTS (SELECT 1 FROM public.methods WHERE code='EPA-IO-3.5'),'New laboratory includes expanded reference definitions');
SELECT is(public.configure_starter_matrix_tests('f9700000-0000-4000-8000-000000000004',(SELECT organization_id FROM public.profiles WHERE id='f9700000-0000-4000-8000-000000000004'),'air',jsonb_build_array(
  jsonb_build_object('parameter_id',(SELECT id FROM public.parameters WHERE name='Lead'),'method_id',(SELECT id FROM public.methods WHERE code='EPA-IO-3.5'),'canonical_unit','µg/m³','mdl',0.01,'loq',0.02,'decimal_places',2,'report_below_mdl_as','<MDL'),
  jsonb_build_object('parameter_id',(SELECT id FROM public.parameters WHERE name='Cadmium'),'method_id',(SELECT id FROM public.methods WHERE code='EPA-IO-3.5'),'canonical_unit','µg/m³','mdl',0.01,'loq',0.02,'decimal_places',2,'report_below_mdl_as','<MDL')
)),2,'Batch activates only expressly configured air metals');
SELECT is((SELECT count(*) FROM public.parameter_configs WHERE matrix='air'),2::bigint,'Both air configurations persisted');
SELECT throws_ok($$ SELECT public.configure_starter_matrix_tests('f9700000-0000-4000-8000-000000000004',(SELECT organization_id FROM public.profiles WHERE id='f9700000-0000-4000-8000-000000000004'),'seawater',jsonb_build_array(
  jsonb_build_object('parameter_id',(SELECT id FROM public.parameters WHERE name='Lead'),'method_id',(SELECT id FROM public.methods WHERE code='EPA-200.10'),'canonical_unit','µg/L','mdl',0.01,'loq',0.02,'decimal_places',2,'report_below_mdl_as','<MDL'),
  jsonb_build_object('parameter_id',(SELECT id FROM public.parameters WHERE name='Cadmium'),'method_id',(SELECT id FROM public.methods WHERE code='EPA-200.10'),'canonical_unit','µg/L','mdl',0.1,'decimal_places',2,'report_below_mdl_as','<MDL')
)) $$,'23514',NULL,'Missing LOQ rejects full batch');
SELECT is((SELECT count(*) FROM public.parameter_configs WHERE matrix='seawater'),0::bigint,'Failed batch rolls back valid earlier row');

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
