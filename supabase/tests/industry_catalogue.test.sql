-- Multi-industry onboarding, catalogue isolation, idempotency and end-to-end matrix assignment.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(21);
INSERT INTO auth.users(id,email) VALUES
 ('f9900000-0000-4000-8000-000000000001','industry-a@catalogue.test'),
 ('f9900000-0000-4000-8000-000000000002','industry-b@catalogue.test'),
 ('f9900000-0000-4000-8000-000000000003','industry-supervisor@catalogue.test');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f9900000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT lives_ok($$SELECT public.register_organization_with_packs('f9900000-0000-4000-8000-000000000001','Industry A','industry-a',ARRAY['petrochemical','food_beverage'])$$,'Register a multidisciplinary laboratory');
SELECT is((SELECT count(*) FROM public.lab_starter_packs),2::bigint,'Both starter packs installed');
SELECT ok(EXISTS (SELECT 1 FROM public.lab_matrices WHERE code='diesel') AND EXISTS(SELECT 1 FROM public.lab_matrices WHERE code='food_meat') AND NOT EXISTS(SELECT 1 FROM public.lab_matrices WHERE code='air'),'Only selected matrix packs loaded');
SELECT ok(EXISTS (SELECT 1 FROM public.parameters WHERE name='Salmonella Presence/Absence' AND result_type='presence_absence'),'Qualitative pathogen parameter retained');
SELECT is((SELECT count(*) FROM public.parameter_configs),0::bigint,'No unvalidated industry tests activated');
SELECT is(public.install_lab_starter_packs(auth.uid(),public.get_my_org_id(),ARRAY['petrochemical','food_beverage']),'{"methods":0,"parameters":0,"configurations":0,"matrices":0}'::jsonb,'Reinstall preserves the catalogue');
SELECT throws_ok($$SELECT public.install_lab_starter_packs(auth.uid(),public.get_my_org_id(),ARRAY['agricultural','not_a_pack'])$$,'23514',NULL,'Invalid pack selection fails atomically');
SELECT is((SELECT count(*) FROM public.lab_starter_packs),2::bigint,'No partial pack installation');
SELECT lives_ok($$SELECT public.install_lab_starter_packs(auth.uid(),public.get_my_org_id(),ARRAY['agricultural','construction_geotechnical'])$$,'Add agricultural and engineering packs');
SELECT is((SELECT count(*) FROM public.lab_starter_packs),4::bigint,'Four industry starter packs available');
SELECT is(jsonb_array_length(public.get_lab_matrix_catalogue(auth.uid(),public.get_my_org_id())->'profiles'),639,'All four industry references returned');
SELECT is(public.create_lab_matrix(auth.uid(),public.get_my_org_id(),'hydraulic_fluid','Hydraulic Fluid'),'hydraulic_fluid','Administrator can create private custom matrix');
SELECT throws_ok($$SELECT public.create_lab_matrix(auth.uid(),public.get_my_org_id(),'air','Air')$$,'23514',NULL,'Reserved pack matrix cannot be shadowed');
SELECT throws_ok($$INSERT INTO public.lab_matrices(organization_id,code,label) VALUES(public.get_my_org_id(),'direct_insert','Direct insert')$$,'42501',NULL,'Direct registry mutations not allowed');
RESET ROLE;
INSERT INTO public.clients(id,name,organization_id) VALUES
 ('f9900000-0000-4000-8000-000000000051','Industry client',(SELECT organization_id FROM public.profiles WHERE id='f9900000-0000-4000-8000-000000000001'));
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 ('f9900000-0000-4000-8000-000000000052','INDUSTRY-TEST','Industry project','f9900000-0000-4000-8000-000000000051',(SELECT organization_id FROM public.profiles WHERE id='f9900000-0000-4000-8000-000000000001'));
UPDATE public.profiles SET organization_id=(SELECT organization_id FROM public.profiles WHERE id='f9900000-0000-4000-8000-000000000001') WHERE id='f9900000-0000-4000-8000-000000000003';
INSERT INTO public.user_roles(user_id,role,organization_id) SELECT id,'lab_supervisor',organization_id FROM public.profiles WHERE id='f9900000-0000-4000-8000-000000000003';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f9900000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.create_lab_matrix(auth.uid(),public.get_my_org_id(),'forbidden','Forbidden')$$,'42501',NULL,'Supervisor cannot mutate registry');
SET LOCAL "request.jwt.claims" TO '{"sub":"f9900000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT is(public.configure_starter_matrix_tests(auth.uid(),public.get_my_org_id(),'diesel',jsonb_build_array(jsonb_build_object(
 'parameter_id',(SELECT id FROM public.parameters WHERE name='Density' AND lab_section='instrumentation'),
 'method_id',(SELECT id FROM public.methods WHERE code='ASTM-D4052'),'canonical_unit','kg/m³','mdl',0,'loq',0,'decimal_places',2,'report_below_mdl_as','<MDL'))),1,'Approved diesel density method configured');
SELECT is(public.register_samples_with_tests(auth.uid(),public.get_my_org_id(),'f9900000-0000-4000-8000-000000000052',
 '[{"project_id":"f9900000-0000-4000-8000-000000000052","sample_id":"INDUSTRY-001","field_id":"D-001","matrix":"diesel","collection_date":"2026-12-15"}]',
 ARRAY(SELECT id FROM public.parameter_configs WHERE matrix='diesel')),1,'New pack matrix works through actual sample registration');
SELECT lives_ok($$INSERT INTO public.parameter_configs(parameter_id,method_id,matrix,canonical_unit,mdl,loq,organization_id)
 SELECT p.id,m.id,'hydraulic_fluid','kg/m³',0,0,public.get_my_org_id() FROM public.parameters p CROSS JOIN public.methods m
 WHERE p.name='Density' AND p.lab_section='instrumentation' AND m.code='ASTM-D4052'$$,'Custom matrix accepts a laboratory-owned test configuration');
SELECT is(public.register_samples_with_tests(auth.uid(),public.get_my_org_id(),'f9900000-0000-4000-8000-000000000052',
 '[{"project_id":"f9900000-0000-4000-8000-000000000052","sample_id":"INDUSTRY-002","field_id":"H-001","matrix":"hydraulic_fluid","collection_date":"2026-12-15"}]',
 ARRAY(SELECT id FROM public.parameter_configs WHERE matrix='hydraulic_fluid')),1,'Custom matrix works through actual sample registration');
SET LOCAL "request.jwt.claims" TO '{"sub":"f9900000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($$SELECT public.register_organization('f9900000-0000-4000-8000-000000000002','Industry B','industry-b')$$,'Legacy registration retains environmental catalogue');
SELECT ok(EXISTS(SELECT 1 FROM public.lab_matrices WHERE code='surface_water') AND NOT EXISTS(SELECT 1 FROM public.lab_matrices WHERE code IN ('diesel','hydraulic_fluid')),'Other tenant cannot see installed or custom matrix rows');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
