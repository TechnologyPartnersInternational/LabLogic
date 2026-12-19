BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f1800000-0000-4000-8000-000000000001','Registration synthetic lab','package-synthetic-lab'),
 ('f1800000-0000-4000-8000-000000000002','Other synthetic lab','package-other-lab');
INSERT INTO auth.users(id,email) VALUES
 ('f1800000-0000-4000-8000-000000000003','package-admin@synthetic.test'),
 ('f1800000-0000-4000-8000-000000000004','package-qa@synthetic.test');
UPDATE public.profiles SET organization_id='f1800000-0000-4000-8000-000000000001'
 WHERE id IN ('f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000004');
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
 ('f1800000-0000-4000-8000-000000000003','admin','f1800000-0000-4000-8000-000000000001'),
 ('f1800000-0000-4000-8000-000000000004','qa_officer','f1800000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f1800000-0000-4000-8000-000000000005','Synthetic client','f1800000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 ('f1800000-0000-4000-8000-000000000006','SYN-REG','Synthetic registration','f1800000-0000-4000-8000-000000000005','f1800000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f1800000-0000-4000-8000-000000000007','SYN-REG','Synthetic method','Laboratory','f1800000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,organization_id) VALUES
 ('f1800000-0000-4000-8000-000000000008','Synthetic analyte','SYN','wet_chemistry','Synthetic','f1800000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f1800000-0000-4000-8000-000000000009','f1800000-0000-4000-8000-000000000008','surface_water','f1800000-0000-4000-8000-000000000007','mg/L',0,0,1,'f1800000-0000-4000-8000-000000000001'),
 ('f1800000-0000-4000-8000-000000000010','f1800000-0000-4000-8000-000000000008','sediment','f1800000-0000-4000-8000-000000000007','mg/kg',0,0,1,'f1800000-0000-4000-8000-000000000001');
INSERT INTO public.departments(id,name,slug,organization_id,is_active) VALUES ('f1800000-0000-4000-8000-000000000011','Package synthetic department','package-department','f1800000-0000-4000-8000-000000000001',true);
UPDATE public.parameters SET department_id='f1800000-0000-4000-8000-000000000011' WHERE id='f1800000-0000-4000-8000-000000000008';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f1800000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT public.create_test_package_for_actor('f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000001','Water package','f1800000-0000-4000-8000-000000000011','surface_water',ARRAY['f1800000-0000-4000-8000-000000000009']::uuid[]) AS package_id \gset
SELECT is((SELECT count(*) FROM public.test_package_parameters WHERE test_package_id=:'package_id'::uuid),1::bigint,'Exact package membership persisted');
SELECT is(public.resolve_test_package_for_actor('f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000001',:'package_id'::uuid,'surface_water'),ARRAY['f1800000-0000-4000-8000-000000000009']::uuid[],'Package resolves to exact matrix test');
SELECT is(public.register_samples_with_tests('f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000001','f1800000-0000-4000-8000-000000000006',
 '[{"project_id":"f1800000-0000-4000-8000-000000000006","sample_id":"PACKAGE-001","field_id":"W1","matrix":"surface_water","collection_date":"2026-01-01"}]'::jsonb,
 public.resolve_test_package_for_actor('f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000001',:'package_id'::uuid,'surface_water')),1,'Resolved package registers a sample');
SELECT is((SELECT array_agg(r.parameter_config_id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.sample_id='PACKAGE-001'),ARRAY['f1800000-0000-4000-8000-000000000009']::uuid[],'Only the package test is assigned');
SELECT throws_ok($$SELECT public.create_test_package_for_actor('f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000001','Bad package','f1800000-0000-4000-8000-000000000011','surface_water',ARRAY['f1800000-0000-4000-8000-000000000010']::uuid[])$$,'23514',NULL,'Wrong matrix selection refused');
SELECT is((SELECT count(*) FROM public.test_packages WHERE name='Bad package'),0::bigint,'Failed package leaves no parent');
SELECT throws_ok(format('SELECT public.resolve_test_package_for_actor(%L,%L,%L,%L)','f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000002',:'package_id','surface_water'),'42501',NULL,'Foreign laboratory identity rejected');
SELECT throws_ok(format('SELECT public.resolve_test_package_for_actor(%L,%L,%L,%L)','f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000001',:'package_id','sediment'),'23514',NULL,'Package cannot apply to another matrix');
SET LOCAL "request.jwt.claims" TO '{"sub":"f1800000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok(format('SELECT public.resolve_test_package_for_actor(%L,%L,%L,%L)','f1800000-0000-4000-8000-000000000004','f1800000-0000-4000-8000-000000000001',:'package_id','surface_water'),'42501',NULL,'QA-only cannot resolve registration package');
SELECT throws_ok($$SELECT public.create_test_package_for_actor('f1800000-0000-4000-8000-000000000004','f1800000-0000-4000-8000-000000000001','QA package','f1800000-0000-4000-8000-000000000011','surface_water',ARRAY['f1800000-0000-4000-8000-000000000009']::uuid[])$$,'42501',NULL,'QA-only cannot create package');
RESET ROLE;
UPDATE public.departments SET is_active=false WHERE id='f1800000-0000-4000-8000-000000000011';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f1800000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok(format('SELECT public.resolve_test_package_for_actor(%L,%L,%L,%L)','f1800000-0000-4000-8000-000000000003','f1800000-0000-4000-8000-000000000001',:'package_id','surface_water'),'23514',NULL,'Inactive department package cannot apply');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
