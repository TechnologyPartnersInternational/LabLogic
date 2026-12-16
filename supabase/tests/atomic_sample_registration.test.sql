BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f2400000-0000-4000-8000-000000000001','Registration synthetic lab','registration-synthetic-lab'),
 ('f2400000-0000-4000-8000-000000000002','Other synthetic lab','registration-other-lab');
INSERT INTO auth.users(id,email) VALUES
 ('f2400000-0000-4000-8000-000000000003','registration-admin@synthetic.test'),
 ('f2400000-0000-4000-8000-000000000004','registration-qa@synthetic.test');
UPDATE public.profiles SET organization_id='f2400000-0000-4000-8000-000000000001'
 WHERE id IN ('f2400000-0000-4000-8000-000000000003','f2400000-0000-4000-8000-000000000004');
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
 ('f2400000-0000-4000-8000-000000000003','admin','f2400000-0000-4000-8000-000000000001'),
 ('f2400000-0000-4000-8000-000000000004','qa_officer','f2400000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f2400000-0000-4000-8000-000000000005','Synthetic client','f2400000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 ('f2400000-0000-4000-8000-000000000006','SYN-REG','Synthetic registration','f2400000-0000-4000-8000-000000000005','f2400000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f2400000-0000-4000-8000-000000000007','SYN-REG','Synthetic method','Laboratory','f2400000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,organization_id) VALUES
 ('f2400000-0000-4000-8000-000000000008','Synthetic analyte','SYN','wet_chemistry','Synthetic','f2400000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f2400000-0000-4000-8000-000000000009','f2400000-0000-4000-8000-000000000008','surface_water','f2400000-0000-4000-8000-000000000007','mg/L',0,0,1,'f2400000-0000-4000-8000-000000000001'),
 ('f2400000-0000-4000-8000-000000000010','f2400000-0000-4000-8000-000000000008','sediment','f2400000-0000-4000-8000-000000000007','mg/kg',0,0,1,'f2400000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2400000-0000-4000-8000-000000000003","role":"authenticated"}';

SELECT is(public.register_samples_with_tests(
 'f2400000-0000-4000-8000-000000000003','f2400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000006',
 '[{"project_id":"f2400000-0000-4000-8000-000000000006","sample_id":"SYN-REG-001","field_id":"W1","matrix":"surface_water","collection_date":"2026-01-01"},{"project_id":"f2400000-0000-4000-8000-000000000006","sample_id":"SYN-REG-002","field_id":"S1","matrix":"sediment","depth":"0-10","collection_date":"2026-01-01"},{"project_id":"f2400000-0000-4000-8000-000000000006","sample_id":"SYN-REG-006","field_id":"S1","matrix":"sediment","depth":"10-20","collection_date":"2026-01-01"}]'::jsonb,
 ARRAY['f2400000-0000-4000-8000-000000000009','f2400000-0000-4000-8000-000000000010']::uuid[]),3,'Mixed matrix batch with depth variants succeeds');
SELECT is((SELECT count(DISTINCT sample_id) FROM public.samples WHERE project_id='f2400000-0000-4000-8000-000000000006'),3::bigint,'Unique laboratory ID per physical specimen');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f2400000-0000-4000-8000-000000000006' AND field_id='S1'),2::bigint,'Depth specimens preserve shared field ID');
SELECT is((SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id JOIN public.parameter_configs c ON c.id=r.parameter_config_id
 WHERE s.project_id='f2400000-0000-4000-8000-000000000006' AND c.matrix=s.matrix AND r.status='draft'),3::bigint,'Exactly one correct-matrix test per sample');
SELECT is((SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
 WHERE s.project_id='f2400000-0000-4000-8000-000000000006'),3::bigint,'No cross-matrix placeholders');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f2400000-0000-4000-8000-000000000006' AND status='received'),3::bigint,'Blank assigned tests keep new samples received');
SELECT throws_ok($m$INSERT INTO public.results(sample_id,parameter_config_id,organization_id,entered_by,status)
 SELECT id,'f2400000-0000-4000-8000-000000000010','f2400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000003','draft'
 FROM public.samples WHERE project_id='f2400000-0000-4000-8000-000000000006' AND sample_id='SYN-REG-001'$m$,'23514',NULL,'Direct wrong-matrix assignment rejected');
SELECT throws_ok($m$UPDATE public.samples SET matrix='sediment' WHERE project_id='f2400000-0000-4000-8000-000000000006' AND sample_id='SYN-REG-001'$m$,'23514',NULL,'Assigned sample matrix cannot change silently');
SELECT throws_ok($q$UPDATE public.samples SET status='completed' WHERE project_id='f2400000-0000-4000-8000-000000000006'$q$,'42501',NULL,'Direct client sample completion rejected');
SELECT throws_ok($$
 SELECT public.register_samples_with_tests('f2400000-0000-4000-8000-000000000003','f2400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000006',
 '[{"project_id":"f2400000-0000-4000-8000-000000000006","sample_id":"SYN-REG-003","field_id":"W2","matrix":"surface_water","collection_date":"2026-01-01"},{"project_id":"f2400000-0000-4000-8000-000000000006","sample_id":"SYN-REG-004","field_id":"S2","matrix":"sediment","collection_date":"2026-01-01"}]',
 ARRAY['f2400000-0000-4000-8000-000000000009']::uuid[])
$$,'23514',NULL,'Missing test for last sample rejects whole batch');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f2400000-0000-4000-8000-000000000006'),3::bigint,'No orphan samples after a partial failure');
SELECT throws_ok($$
 SELECT public.register_samples_with_tests('f2400000-0000-4000-8000-000000000003','f2400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000006',
 '[{"project_id":"f2400000-0000-4000-8000-000000000006","sample_id":"SYN-REG-001","field_id":"W3","matrix":"surface_water","collection_date":"2026-01-01"}]',
 ARRAY['f2400000-0000-4000-8000-000000000009']::uuid[])
$$,'PT409',NULL,'Existing sample ID cannot be reused');
SELECT throws_ok($$
 SELECT public.register_samples_with_tests('f2400000-0000-4000-8000-000000000003','f2400000-0000-4000-8000-000000000002','f2400000-0000-4000-8000-000000000006','[]',ARRAY[]::uuid[])
$$,'42501',NULL,'Wrong laboratory identity rejected');
SELECT throws_ok($$
 SELECT public.register_samples_with_tests('f2400000-0000-4000-8000-000000000003','f2400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000006',
 '[{"project_id":"f2400000-0000-4000-8000-000000000006","sample_id":"SYN-REG-005","field_id":"W4","matrix":"surface_water","collection_date":"2026-01-01"}]',ARRAY[]::uuid[])
$$,'22023',NULL,'No tests rejected before sample write');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($$
 SELECT public.register_samples_with_tests('f2400000-0000-4000-8000-000000000004','f2400000-0000-4000-8000-000000000001','f2400000-0000-4000-8000-000000000006','[]',ARRAY[]::uuid[])
$$,'42501',NULL,'QA-only cannot register tests or samples via this route');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;

