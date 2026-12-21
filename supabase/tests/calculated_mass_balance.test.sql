BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();

-- CALC_TDS_CHECK: isolated synthetic organization and exact-basis measured inputs.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO auth.users(id,email) VALUES ('f3400000-0000-4000-8000-000000000002','balance-0-2@synthetic.test'),('f3400000-0000-4000-8000-000000000003','balance-0-3@synthetic.test'),('f3400000-0000-4000-8000-000000000004','balance-0-4@synthetic.test'),('f3400000-0000-4000-8000-000000000005','balance-0-5@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3400000-0000-4000-8000-000000000001','Synthetic mass balance 0','synthetic-mass-balance-0');
UPDATE public.profiles SET organization_id='f3400000-0000-4000-8000-000000000001',full_name='Synthetic '||id::text WHERE id IN ('f3400000-0000-4000-8000-000000000002','f3400000-0000-4000-8000-000000000003','f3400000-0000-4000-8000-000000000004','f3400000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3400000-0000-4000-8000-000000000006','Wet chemistry','balance-0','f3400000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3400000-0000-4000-8000-000000000002','admin',NULL,'f3400000-0000-4000-8000-000000000001'),('f3400000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3400000-0000-4000-8000-000000000006','f3400000-0000-4000-8000-000000000001'),('f3400000-0000-4000-8000-000000000004','lab_supervisor','f3400000-0000-4000-8000-000000000006','f3400000-0000-4000-8000-000000000001'),('f3400000-0000-4000-8000-000000000005','qa_officer',NULL,'f3400000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3400000-0000-4000-8000-000000000007','Synthetic client','f3400000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f3400000-0000-4000-8000-000000000008','BAL-0','Synthetic balance','f3400000-0000-4000-8000-000000000007','f3400000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f3400000-0000-4000-8000-000000000009','f3400000-0000-4000-8000-000000000008','BAL-S0','surface_water',current_date,'f3400000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3400000-0000-4000-8000-000000000010','BAL-M','Synthetic measured method','EPA','f3400000-0000-4000-8000-000000000001'),('f3400000-0000-4000-8000-000000000011','CALC_TDS_CHECK','Synthetic fixed balance','Laboratory','f3400000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f3400000-0000-4000-8000-000000000012','Total Solids','TS','wet_chemistry','Physico-Chemical','f3400000-0000-4000-8000-000000000006','f3400000-0000-4000-8000-000000000001'),
 ('f3400000-0000-4000-8000-000000000013','Total Suspended Solids','TSS','wet_chemistry','Physico-Chemical','f3400000-0000-4000-8000-000000000006','f3400000-0000-4000-8000-000000000001'),
 ('f3400000-0000-4000-8000-000000000019','TDS (calc)','TDS (calc)','wet_chemistry','Physico-Chemical','f3400000-0000-4000-8000-000000000006','f3400000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3400000-0000-4000-8000-000000000020','f3400000-0000-4000-8000-000000000012','surface_water','f3400000-0000-4000-8000-000000000010','mg/L',0,0,2,'f3400000-0000-4000-8000-000000000001'),
 ('f3400000-0000-4000-8000-000000000021','f3400000-0000-4000-8000-000000000013','surface_water','f3400000-0000-4000-8000-000000000010','mg/L',0,0,2,'f3400000-0000-4000-8000-000000000001'),
 ('f3400000-0000-4000-8000-000000000029','f3400000-0000-4000-8000-000000000019','surface_water','f3400000-0000-4000-8000-000000000011','mg/L',0,0,3,'f3400000-0000-4000-8000-000000000001');
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides) VALUES ('f3400000-0000-4000-8000-000000000001','CALC_TDS_CHECK','TDS (calc)','solids',true,'{"persist_authorized":1}'::jsonb);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3400000-0000-4000-8000-000000000030','f3400000-0000-4000-8000-000000000009','f3400000-0000-4000-8000-000000000020','f3400000-0000-4000-8000-000000000003','f3400000-0000-4000-8000-000000000001','draft','120.1234',120.1234,'mg/L','mg/L',false),
 ('f3400000-0000-4000-8000-000000000031','f3400000-0000-4000-8000-000000000009','f3400000-0000-4000-8000-000000000021','f3400000-0000-4000-8000-000000000003','f3400000-0000-4000-8000-000000000001','draft','45',45,'mg/L','mg/L',false),
 ('f3400000-0000-4000-8000-000000000039','f3400000-0000-4000-8000-000000000009','f3400000-0000-4000-8000-000000000029','f3400000-0000-4000-8000-000000000002','f3400000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'))$q$,'23514',NULL,'CALC_TDS_CHECK: unapproved inputs refused');
SELECT throws_ok($q$UPDATE public.results SET entered_value='999',canonical_value=999,entered_by='f3400000-0000-4000-8000-000000000003' WHERE id='f3400000-0000-4000-8000-000000000039'$q$,'42501',NULL,'CALC_TDS_CHECK: direct manual entry refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3400000-0000-4000-8000-000000000030','f3400000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_TDS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3400000-0000-4000-8000-000000000030','f3400000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_TDS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3400000-0000-4000-8000-000000000030','f3400000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_TDS_CHECK: independently approved');
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'))$q$,'42501',NULL,'CALC_TDS_CHECK: QA cannot enter analyst result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039')),75.1234::numeric,'CALC_TDS_CHECK: authoritative expected result');
SELECT ok((SELECT is_calculated AND canonical_value=75.1234 AND calculation_provenance_id IS NOT NULL FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'),'CALC_TDS_CHECK: value stored in ordinary result');
SELECT ok((SELECT formula_version='mass-balance-v2' AND jsonb_array_length(input_snapshots)=2 FROM public.result_calculation_provenance WHERE result_id='f3400000-0000-4000-8000-000000000039'),'CALC_TDS_CHECK: source approval evidence and formula stored');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: independently approved');
SELECT throws_ok($q$SELECT public.reopen_approved_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'),(SELECT approved_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'),'')$q$,'22023',NULL,'CALC_TDS_CHECK: direct calculated reopen requires reason');
SELECT lives_ok($q$SELECT public.reopen_approved_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'),(SELECT approved_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'),'Synthetic QA calculation correction')$q$,'CALC_TDS_CHECK: QA can reopen approved calculation directly');
SELECT ok((SELECT status='draft' AND canonical_value IS NULL AND calculation_provenance_id IS NULL AND revision_reason='Synthetic QA calculation correction' FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'),'CALC_TDS_CHECK: direct reopen clears value, retains reason');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f3400000-0000-4000-8000-000000000039'),1::bigint,'CALC_TDS_CHECK: prior approval retained');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039')),75.1234::numeric,'CALC_TDS_CHECK: recalculation from unchanged measured approvals');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: independently approved');
SELECT lives_ok($q$SELECT public.reopen_approved_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000030',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000030'),(SELECT approved_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000030'),'Synthetic measured input correction')$q$,'CALC_TDS_CHECK: reopen measured dependency');
SELECT ok((SELECT status='draft' AND canonical_value IS NULL AND calculation_provenance_id IS NULL FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'),'CALC_TDS_CHECK: dependent result invalidated');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.release_project('f3400000-0000-4000-8000-000000000008')$q$,'23514',NULL,'CALC_TDS_CHECK: invalidated result blocks release');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039'))$q$,'23514',NULL,'CALC_TDS_CHECK: cannot use unapproved revision');
SELECT isnt_empty($q$UPDATE public.results SET entered_value='130',canonical_value=130,draft_edit_reason='Synthetic input correction',draft_edit_number=draft_edit_number+1 WHERE id='f3400000-0000-4000-8000-000000000030' RETURNING id$q$,'CALC_TDS_CHECK: measured value corrected');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3400000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TDS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3400000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TDS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3400000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TDS_CHECK: independently approved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3400000-0000-4000-8000-000000000008','f3400000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3400000-0000-4000-8000-000000000039')),85::numeric,'CALC_TDS_CHECK: recomputed from new approval');
SELECT is((SELECT count(*) FROM public.result_calculation_provenance WHERE result_id='f3400000-0000-4000-8000-000000000039'),3::bigint,'CALC_TDS_CHECK: all calculation events retained');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3400000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TDS_CHECK: independently approved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3400000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.release_project('f3400000-0000-4000-8000-000000000008')$q$,'CALC_TDS_CHECK: reapproved project releases');
RESET ROLE;
SET LOCAL ROLE service_role;
SELECT is((SELECT (a->'analytical_value'->>'canonical_value_text')::numeric FROM jsonb_array_elements(public.certificate_source('f3400000-0000-4000-8000-000000000005','f3400000-0000-4000-8000-000000000008',true)::jsonb->'results') a WHERE a->>'result_id'='f3400000-0000-4000-8000-000000000039'),85::numeric,'CALC_TDS_CHECK: certificate uses latest approved computed value');
RESET ROLE;

-- CALC_TS_CHECK: isolated synthetic organization and exact-basis measured inputs.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO auth.users(id,email) VALUES ('f3410000-0000-4000-8000-000000000002','balance-1-2@synthetic.test'),('f3410000-0000-4000-8000-000000000003','balance-1-3@synthetic.test'),('f3410000-0000-4000-8000-000000000004','balance-1-4@synthetic.test'),('f3410000-0000-4000-8000-000000000005','balance-1-5@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3410000-0000-4000-8000-000000000001','Synthetic mass balance 1','synthetic-mass-balance-1');
UPDATE public.profiles SET organization_id='f3410000-0000-4000-8000-000000000001',full_name='Synthetic '||id::text WHERE id IN ('f3410000-0000-4000-8000-000000000002','f3410000-0000-4000-8000-000000000003','f3410000-0000-4000-8000-000000000004','f3410000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3410000-0000-4000-8000-000000000006','Wet chemistry','balance-1','f3410000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3410000-0000-4000-8000-000000000002','admin',NULL,'f3410000-0000-4000-8000-000000000001'),('f3410000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3410000-0000-4000-8000-000000000006','f3410000-0000-4000-8000-000000000001'),('f3410000-0000-4000-8000-000000000004','lab_supervisor','f3410000-0000-4000-8000-000000000006','f3410000-0000-4000-8000-000000000001'),('f3410000-0000-4000-8000-000000000005','qa_officer',NULL,'f3410000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3410000-0000-4000-8000-000000000007','Synthetic client','f3410000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f3410000-0000-4000-8000-000000000008','BAL-1','Synthetic balance','f3410000-0000-4000-8000-000000000007','f3410000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f3410000-0000-4000-8000-000000000009','f3410000-0000-4000-8000-000000000008','BAL-S1','surface_water',current_date,'f3410000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3410000-0000-4000-8000-000000000010','BAL-M','Synthetic measured method','EPA','f3410000-0000-4000-8000-000000000001'),('f3410000-0000-4000-8000-000000000011','CALC_TS_CHECK','Synthetic fixed balance','Laboratory','f3410000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f3410000-0000-4000-8000-000000000012','Total Suspended Solids','TSS','wet_chemistry','Physico-Chemical','f3410000-0000-4000-8000-000000000006','f3410000-0000-4000-8000-000000000001'),
 ('f3410000-0000-4000-8000-000000000013','Total Dissolved Solids','TDS','wet_chemistry','Physico-Chemical','f3410000-0000-4000-8000-000000000006','f3410000-0000-4000-8000-000000000001'),
 ('f3410000-0000-4000-8000-000000000019','TS (calc)','TS (calc)','wet_chemistry','Physico-Chemical','f3410000-0000-4000-8000-000000000006','f3410000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3410000-0000-4000-8000-000000000020','f3410000-0000-4000-8000-000000000012','surface_water','f3410000-0000-4000-8000-000000000010','mg/L',0,0,2,'f3410000-0000-4000-8000-000000000001'),
 ('f3410000-0000-4000-8000-000000000021','f3410000-0000-4000-8000-000000000013','surface_water','f3410000-0000-4000-8000-000000000010','mg/L',0,0,2,'f3410000-0000-4000-8000-000000000001'),
 ('f3410000-0000-4000-8000-000000000029','f3410000-0000-4000-8000-000000000019','surface_water','f3410000-0000-4000-8000-000000000011','mg/L',0,0,0,'f3410000-0000-4000-8000-000000000001');
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides) VALUES ('f3410000-0000-4000-8000-000000000001','CALC_TS_CHECK','TS (calc)','solids',true,'{"persist_authorized":1}'::jsonb);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3410000-0000-4000-8000-000000000030','f3410000-0000-4000-8000-000000000009','f3410000-0000-4000-8000-000000000020','f3410000-0000-4000-8000-000000000003','f3410000-0000-4000-8000-000000000001','draft','45',45,'mg/L','mg/L',false),
 ('f3410000-0000-4000-8000-000000000031','f3410000-0000-4000-8000-000000000009','f3410000-0000-4000-8000-000000000021','f3410000-0000-4000-8000-000000000003','f3410000-0000-4000-8000-000000000001','draft','75',75,'mg/L','mg/L',false),
 ('f3410000-0000-4000-8000-000000000039','f3410000-0000-4000-8000-000000000009','f3410000-0000-4000-8000-000000000029','f3410000-0000-4000-8000-000000000002','f3410000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'))$q$,'23514',NULL,'CALC_TS_CHECK: unapproved inputs refused');
SELECT throws_ok($q$UPDATE public.results SET entered_value='999',canonical_value=999,entered_by='f3410000-0000-4000-8000-000000000003' WHERE id='f3410000-0000-4000-8000-000000000039'$q$,'42501',NULL,'CALC_TS_CHECK: direct manual entry refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3410000-0000-4000-8000-000000000030','f3410000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_TS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3410000-0000-4000-8000-000000000030','f3410000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_TS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3410000-0000-4000-8000-000000000030','f3410000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_TS_CHECK: independently approved');
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'))$q$,'42501',NULL,'CALC_TS_CHECK: QA cannot enter analyst result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039')),120::numeric,'CALC_TS_CHECK: authoritative expected result');
SELECT ok((SELECT is_calculated AND canonical_value=120 AND calculation_provenance_id IS NOT NULL FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'),'CALC_TS_CHECK: value stored in ordinary result');
SELECT ok((SELECT formula_version='mass-balance-v2' AND jsonb_array_length(input_snapshots)=2 FROM public.result_calculation_provenance WHERE result_id='f3410000-0000-4000-8000-000000000039'),'CALC_TS_CHECK: source approval evidence and formula stored');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: independently approved');
SELECT throws_ok($q$SELECT public.reopen_approved_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'),(SELECT approved_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'),'')$q$,'22023',NULL,'CALC_TS_CHECK: direct calculated reopen requires reason');
SELECT lives_ok($q$SELECT public.reopen_approved_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'),(SELECT approved_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'),'Synthetic QA calculation correction')$q$,'CALC_TS_CHECK: QA can reopen approved calculation directly');
SELECT ok((SELECT status='draft' AND canonical_value IS NULL AND calculation_provenance_id IS NULL AND revision_reason='Synthetic QA calculation correction' FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'),'CALC_TS_CHECK: direct reopen clears value, retains reason');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f3410000-0000-4000-8000-000000000039'),1::bigint,'CALC_TS_CHECK: prior approval retained');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039')),120::numeric,'CALC_TS_CHECK: recalculation from unchanged measured approvals');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: independently approved');
SELECT lives_ok($q$SELECT public.reopen_approved_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000030',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000030'),(SELECT approved_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000030'),'Synthetic measured input correction')$q$,'CALC_TS_CHECK: reopen measured dependency');
SELECT ok((SELECT status='draft' AND canonical_value IS NULL AND calculation_provenance_id IS NULL FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'),'CALC_TS_CHECK: dependent result invalidated');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.release_project('f3410000-0000-4000-8000-000000000008')$q$,'23514',NULL,'CALC_TS_CHECK: invalidated result blocks release');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039'))$q$,'23514',NULL,'CALC_TS_CHECK: cannot use unapproved revision');
SELECT isnt_empty($q$UPDATE public.results SET entered_value='55',canonical_value=55,draft_edit_reason='Synthetic input correction',draft_edit_number=draft_edit_number+1 WHERE id='f3410000-0000-4000-8000-000000000030' RETURNING id$q$,'CALC_TS_CHECK: measured value corrected');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3410000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3410000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3410000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TS_CHECK: independently approved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3410000-0000-4000-8000-000000000008','f3410000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3410000-0000-4000-8000-000000000039')),130::numeric,'CALC_TS_CHECK: recomputed from new approval');
SELECT is((SELECT count(*) FROM public.result_calculation_provenance WHERE result_id='f3410000-0000-4000-8000-000000000039'),3::bigint,'CALC_TS_CHECK: all calculation events retained');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3410000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TS_CHECK: independently approved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3410000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.release_project('f3410000-0000-4000-8000-000000000008')$q$,'CALC_TS_CHECK: reapproved project releases');
RESET ROLE;
SET LOCAL ROLE service_role;
SELECT is((SELECT (a->'analytical_value'->>'canonical_value_text')::numeric FROM jsonb_array_elements(public.certificate_source('f3410000-0000-4000-8000-000000000005','f3410000-0000-4000-8000-000000000008',true)::jsonb->'results') a WHERE a->>'result_id'='f3410000-0000-4000-8000-000000000039'),130::numeric,'CALC_TS_CHECK: certificate uses latest approved computed value');
RESET ROLE;

-- CALC_ORG_N: isolated synthetic organization and exact-basis measured inputs.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO auth.users(id,email) VALUES ('f3420000-0000-4000-8000-000000000002','balance-2-2@synthetic.test'),('f3420000-0000-4000-8000-000000000003','balance-2-3@synthetic.test'),('f3420000-0000-4000-8000-000000000004','balance-2-4@synthetic.test'),('f3420000-0000-4000-8000-000000000005','balance-2-5@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3420000-0000-4000-8000-000000000001','Synthetic mass balance 2','synthetic-mass-balance-2');
UPDATE public.profiles SET organization_id='f3420000-0000-4000-8000-000000000001',full_name='Synthetic '||id::text WHERE id IN ('f3420000-0000-4000-8000-000000000002','f3420000-0000-4000-8000-000000000003','f3420000-0000-4000-8000-000000000004','f3420000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3420000-0000-4000-8000-000000000006','Wet chemistry','balance-2','f3420000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3420000-0000-4000-8000-000000000002','admin',NULL,'f3420000-0000-4000-8000-000000000001'),('f3420000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3420000-0000-4000-8000-000000000006','f3420000-0000-4000-8000-000000000001'),('f3420000-0000-4000-8000-000000000004','lab_supervisor','f3420000-0000-4000-8000-000000000006','f3420000-0000-4000-8000-000000000001'),('f3420000-0000-4000-8000-000000000005','qa_officer',NULL,'f3420000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3420000-0000-4000-8000-000000000007','Synthetic client','f3420000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f3420000-0000-4000-8000-000000000008','BAL-2','Synthetic balance','f3420000-0000-4000-8000-000000000007','f3420000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f3420000-0000-4000-8000-000000000009','f3420000-0000-4000-8000-000000000008','BAL-S2','surface_water',current_date,'f3420000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3420000-0000-4000-8000-000000000010','BAL-M','Synthetic measured method','EPA','f3420000-0000-4000-8000-000000000001'),('f3420000-0000-4000-8000-000000000011','CALC_ORG_N','Synthetic fixed balance','Laboratory','f3420000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f3420000-0000-4000-8000-000000000012','Total Kjeldahl Nitrogen','TKN','wet_chemistry','Physico-Chemical','f3420000-0000-4000-8000-000000000006','f3420000-0000-4000-8000-000000000001'),
 ('f3420000-0000-4000-8000-000000000013','Ammonia-Nitrogen','NH3-N','wet_chemistry','Physico-Chemical','f3420000-0000-4000-8000-000000000006','f3420000-0000-4000-8000-000000000001'),
 ('f3420000-0000-4000-8000-000000000019','Organic Nitrogen','Org-N','wet_chemistry','Physico-Chemical','f3420000-0000-4000-8000-000000000006','f3420000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3420000-0000-4000-8000-000000000020','f3420000-0000-4000-8000-000000000012','surface_water','f3420000-0000-4000-8000-000000000010','mg/L as N',0,0,2,'f3420000-0000-4000-8000-000000000001'),
 ('f3420000-0000-4000-8000-000000000021','f3420000-0000-4000-8000-000000000013','surface_water','f3420000-0000-4000-8000-000000000010','mg/L as N',0,0,2,'f3420000-0000-4000-8000-000000000001'),
 ('f3420000-0000-4000-8000-000000000029','f3420000-0000-4000-8000-000000000019','surface_water','f3420000-0000-4000-8000-000000000011','mg/L as N',0,0,2,'f3420000-0000-4000-8000-000000000001');
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides) VALUES ('f3420000-0000-4000-8000-000000000001','CALC_ORG_N','Organic Nitrogen','nitrogen',true,'{"persist_authorized":1}'::jsonb);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3420000-0000-4000-8000-000000000030','f3420000-0000-4000-8000-000000000009','f3420000-0000-4000-8000-000000000020','f3420000-0000-4000-8000-000000000003','f3420000-0000-4000-8000-000000000001','draft','12',12,'mg/L as N','mg/L as N',false),
 ('f3420000-0000-4000-8000-000000000031','f3420000-0000-4000-8000-000000000009','f3420000-0000-4000-8000-000000000021','f3420000-0000-4000-8000-000000000003','f3420000-0000-4000-8000-000000000001','draft','3',3,'mg/L as N','mg/L as N',false),
 ('f3420000-0000-4000-8000-000000000039','f3420000-0000-4000-8000-000000000009','f3420000-0000-4000-8000-000000000029','f3420000-0000-4000-8000-000000000002','f3420000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'))$q$,'23514',NULL,'CALC_ORG_N: unapproved inputs refused');
SELECT throws_ok($q$UPDATE public.results SET entered_value='999',canonical_value=999,entered_by='f3420000-0000-4000-8000-000000000003' WHERE id='f3420000-0000-4000-8000-000000000039'$q$,'42501',NULL,'CALC_ORG_N: direct manual entry refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3420000-0000-4000-8000-000000000030','f3420000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_ORG_N: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3420000-0000-4000-8000-000000000030','f3420000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_ORG_N: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3420000-0000-4000-8000-000000000030','f3420000-0000-4000-8000-000000000031') RETURNING id$q$,'CALC_ORG_N: independently approved');
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'))$q$,'42501',NULL,'CALC_ORG_N: QA cannot enter analyst result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039')),9::numeric,'CALC_ORG_N: authoritative expected result');
SELECT ok((SELECT is_calculated AND canonical_value=9 AND calculation_provenance_id IS NOT NULL FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'),'CALC_ORG_N: value stored in ordinary result');
SELECT ok((SELECT formula_version='mass-balance-v2' AND jsonb_array_length(input_snapshots)=2 FROM public.result_calculation_provenance WHERE result_id='f3420000-0000-4000-8000-000000000039'),'CALC_ORG_N: source approval evidence and formula stored');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: independently approved');
SELECT throws_ok($q$SELECT public.reopen_approved_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'),(SELECT approved_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'),'')$q$,'22023',NULL,'CALC_ORG_N: direct calculated reopen requires reason');
SELECT lives_ok($q$SELECT public.reopen_approved_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'),(SELECT approved_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'),'Synthetic QA calculation correction')$q$,'CALC_ORG_N: QA can reopen approved calculation directly');
SELECT ok((SELECT status='draft' AND canonical_value IS NULL AND calculation_provenance_id IS NULL AND revision_reason='Synthetic QA calculation correction' FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'),'CALC_ORG_N: direct reopen clears value, retains reason');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f3420000-0000-4000-8000-000000000039'),1::bigint,'CALC_ORG_N: prior approval retained');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039')),9::numeric,'CALC_ORG_N: recalculation from unchanged measured approvals');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: independently approved');
SELECT lives_ok($q$SELECT public.reopen_approved_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000030',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000030'),(SELECT approved_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000030'),'Synthetic measured input correction')$q$,'CALC_ORG_N: reopen measured dependency');
SELECT ok((SELECT status='draft' AND canonical_value IS NULL AND calculation_provenance_id IS NULL FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'),'CALC_ORG_N: dependent result invalidated');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.release_project('f3420000-0000-4000-8000-000000000008')$q$,'23514',NULL,'CALC_ORG_N: invalidated result blocks release');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039'))$q$,'23514',NULL,'CALC_ORG_N: cannot use unapproved revision');
SELECT isnt_empty($q$UPDATE public.results SET entered_value='22',canonical_value=22,draft_edit_reason='Synthetic input correction',draft_edit_number=draft_edit_number+1 WHERE id='f3420000-0000-4000-8000-000000000030' RETURNING id$q$,'CALC_ORG_N: measured value corrected');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3420000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_ORG_N: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3420000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_ORG_N: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3420000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_ORG_N: independently approved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3420000-0000-4000-8000-000000000008','f3420000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3420000-0000-4000-8000-000000000039')),19::numeric,'CALC_ORG_N: recomputed from new approval');
SELECT is((SELECT count(*) FROM public.result_calculation_provenance WHERE result_id='f3420000-0000-4000-8000-000000000039'),3::bigint,'CALC_ORG_N: all calculation events retained');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3420000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_ORG_N: independently approved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3420000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.release_project('f3420000-0000-4000-8000-000000000008')$q$,'CALC_ORG_N: reapproved project releases');
RESET ROLE;
SET LOCAL ROLE service_role;
SELECT is((SELECT (a->'analytical_value'->>'canonical_value_text')::numeric FROM jsonb_array_elements(public.certificate_source('f3420000-0000-4000-8000-000000000005','f3420000-0000-4000-8000-000000000008',true)::jsonb->'results') a WHERE a->>'result_id'='f3420000-0000-4000-8000-000000000039'),19::numeric,'CALC_ORG_N: certificate uses latest approved computed value');
RESET ROLE;

-- CALC_TN: isolated synthetic organization and exact-basis measured inputs.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO auth.users(id,email) VALUES ('f3430000-0000-4000-8000-000000000002','balance-3-2@synthetic.test'),('f3430000-0000-4000-8000-000000000003','balance-3-3@synthetic.test'),('f3430000-0000-4000-8000-000000000004','balance-3-4@synthetic.test'),('f3430000-0000-4000-8000-000000000005','balance-3-5@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3430000-0000-4000-8000-000000000001','Synthetic mass balance 3','synthetic-mass-balance-3');
UPDATE public.profiles SET organization_id='f3430000-0000-4000-8000-000000000001',full_name='Synthetic '||id::text WHERE id IN ('f3430000-0000-4000-8000-000000000002','f3430000-0000-4000-8000-000000000003','f3430000-0000-4000-8000-000000000004','f3430000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3430000-0000-4000-8000-000000000006','Wet chemistry','balance-3','f3430000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3430000-0000-4000-8000-000000000002','admin',NULL,'f3430000-0000-4000-8000-000000000001'),('f3430000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3430000-0000-4000-8000-000000000006','f3430000-0000-4000-8000-000000000001'),('f3430000-0000-4000-8000-000000000004','lab_supervisor','f3430000-0000-4000-8000-000000000006','f3430000-0000-4000-8000-000000000001'),('f3430000-0000-4000-8000-000000000005','qa_officer',NULL,'f3430000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3430000-0000-4000-8000-000000000007','Synthetic client','f3430000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f3430000-0000-4000-8000-000000000008','BAL-3','Synthetic balance','f3430000-0000-4000-8000-000000000007','f3430000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f3430000-0000-4000-8000-000000000009','f3430000-0000-4000-8000-000000000008','BAL-S3','surface_water',current_date,'f3430000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3430000-0000-4000-8000-000000000010','BAL-M','Synthetic measured method','EPA','f3430000-0000-4000-8000-000000000001'),('f3430000-0000-4000-8000-000000000011','CALC_TN','Synthetic fixed balance','Laboratory','f3430000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f3430000-0000-4000-8000-000000000012','Total Kjeldahl Nitrogen','TKN','wet_chemistry','Physico-Chemical','f3430000-0000-4000-8000-000000000006','f3430000-0000-4000-8000-000000000001'),
 ('f3430000-0000-4000-8000-000000000013','Nitrate-Nitrogen','NO3-N','wet_chemistry','Physico-Chemical','f3430000-0000-4000-8000-000000000006','f3430000-0000-4000-8000-000000000001'),
 ('f3430000-0000-4000-8000-000000000014','Nitrite-Nitrogen','NO2-N','wet_chemistry','Physico-Chemical','f3430000-0000-4000-8000-000000000006','f3430000-0000-4000-8000-000000000001'),
 ('f3430000-0000-4000-8000-000000000019','Total Nitrogen','TN','wet_chemistry','Physico-Chemical','f3430000-0000-4000-8000-000000000006','f3430000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3430000-0000-4000-8000-000000000020','f3430000-0000-4000-8000-000000000012','surface_water','f3430000-0000-4000-8000-000000000010','mg/L as N',0,0,2,'f3430000-0000-4000-8000-000000000001'),
 ('f3430000-0000-4000-8000-000000000021','f3430000-0000-4000-8000-000000000013','surface_water','f3430000-0000-4000-8000-000000000010','mg/L as N',0,0,2,'f3430000-0000-4000-8000-000000000001'),
 ('f3430000-0000-4000-8000-000000000022','f3430000-0000-4000-8000-000000000014','surface_water','f3430000-0000-4000-8000-000000000010','mg/L as N',0,0,2,'f3430000-0000-4000-8000-000000000001'),
 ('f3430000-0000-4000-8000-000000000029','f3430000-0000-4000-8000-000000000019','surface_water','f3430000-0000-4000-8000-000000000011','mg/L as N',0,0,2,'f3430000-0000-4000-8000-000000000001');
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides) VALUES ('f3430000-0000-4000-8000-000000000001','CALC_TN','Total Nitrogen','nitrogen',true,'{"persist_authorized":1}'::jsonb);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3430000-0000-4000-8000-000000000030','f3430000-0000-4000-8000-000000000009','f3430000-0000-4000-8000-000000000020','f3430000-0000-4000-8000-000000000003','f3430000-0000-4000-8000-000000000001','draft','12',12,'mg/L as N','mg/L as N',false),
 ('f3430000-0000-4000-8000-000000000031','f3430000-0000-4000-8000-000000000009','f3430000-0000-4000-8000-000000000021','f3430000-0000-4000-8000-000000000003','f3430000-0000-4000-8000-000000000001','draft','2',2,'mg/L as N','mg/L as N',false),
 ('f3430000-0000-4000-8000-000000000032','f3430000-0000-4000-8000-000000000009','f3430000-0000-4000-8000-000000000022','f3430000-0000-4000-8000-000000000003','f3430000-0000-4000-8000-000000000001','draft','0.5',0.5,'mg/L as N','mg/L as N',false),
 ('f3430000-0000-4000-8000-000000000039','f3430000-0000-4000-8000-000000000009','f3430000-0000-4000-8000-000000000029','f3430000-0000-4000-8000-000000000002','f3430000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'))$q$,'23514',NULL,'CALC_TN: unapproved inputs refused');
SELECT throws_ok($q$UPDATE public.results SET entered_value='999',canonical_value=999,entered_by='f3430000-0000-4000-8000-000000000003' WHERE id='f3430000-0000-4000-8000-000000000039'$q$,'42501',NULL,'CALC_TN: direct manual entry refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3430000-0000-4000-8000-000000000030','f3430000-0000-4000-8000-000000000031','f3430000-0000-4000-8000-000000000032') RETURNING id$q$,'CALC_TN: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3430000-0000-4000-8000-000000000030','f3430000-0000-4000-8000-000000000031','f3430000-0000-4000-8000-000000000032') RETURNING id$q$,'CALC_TN: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3430000-0000-4000-8000-000000000030','f3430000-0000-4000-8000-000000000031','f3430000-0000-4000-8000-000000000032') RETURNING id$q$,'CALC_TN: independently approved');
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'))$q$,'42501',NULL,'CALC_TN: QA cannot enter analyst result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039')),14.5::numeric,'CALC_TN: authoritative expected result');
SELECT ok((SELECT is_calculated AND canonical_value=14.5 AND calculation_provenance_id IS NOT NULL FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'),'CALC_TN: value stored in ordinary result');
SELECT ok((SELECT formula_version='mass-balance-v2' AND jsonb_array_length(input_snapshots)=3 FROM public.result_calculation_provenance WHERE result_id='f3430000-0000-4000-8000-000000000039'),'CALC_TN: source approval evidence and formula stored');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: independently approved');
SELECT throws_ok($q$SELECT public.reopen_approved_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'),(SELECT approved_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'),'')$q$,'22023',NULL,'CALC_TN: direct calculated reopen requires reason');
SELECT lives_ok($q$SELECT public.reopen_approved_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'),(SELECT approved_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'),'Synthetic QA calculation correction')$q$,'CALC_TN: QA can reopen approved calculation directly');
SELECT ok((SELECT status='draft' AND canonical_value IS NULL AND calculation_provenance_id IS NULL AND revision_reason='Synthetic QA calculation correction' FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'),'CALC_TN: direct reopen clears value, retains reason');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f3430000-0000-4000-8000-000000000039'),1::bigint,'CALC_TN: prior approval retained');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039')),14.5::numeric,'CALC_TN: recalculation from unchanged measured approvals');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: independently approved');
SELECT lives_ok($q$SELECT public.reopen_approved_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000030',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000030'),(SELECT approved_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000030'),'Synthetic measured input correction')$q$,'CALC_TN: reopen measured dependency');
SELECT ok((SELECT status='draft' AND canonical_value IS NULL AND calculation_provenance_id IS NULL FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'),'CALC_TN: dependent result invalidated');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.release_project('f3430000-0000-4000-8000-000000000008')$q$,'23514',NULL,'CALC_TN: invalidated result blocks release');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_hardness_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039'))$q$,'23514',NULL,'CALC_TN: cannot use unapproved revision');
SELECT isnt_empty($q$UPDATE public.results SET entered_value='22',canonical_value=22,draft_edit_reason='Synthetic input correction',draft_edit_number=draft_edit_number+1 WHERE id='f3430000-0000-4000-8000-000000000030' RETURNING id$q$,'CALC_TN: measured value corrected');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3430000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TN: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3430000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TN: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3430000-0000-4000-8000-000000000030') RETURNING id$q$,'CALC_TN: independently approved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_hardness_result('f3430000-0000-4000-8000-000000000008','f3430000-0000-4000-8000-000000000039',(SELECT updated_at FROM public.results WHERE id='f3430000-0000-4000-8000-000000000039')),24.5::numeric,'CALC_TN: recomputed from new approval');
SELECT is((SELECT count(*) FROM public.result_calculation_provenance WHERE result_id='f3430000-0000-4000-8000-000000000039'),3::bigint,'CALC_TN: all calculation events retained');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='pending_review' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='reviewed' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($q$UPDATE public.results SET status='approved' WHERE id IN ('f3430000-0000-4000-8000-000000000039') RETURNING id$q$,'CALC_TN: independently approved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3430000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.release_project('f3430000-0000-4000-8000-000000000008')$q$,'CALC_TN: reapproved project releases');
RESET ROLE;
SET LOCAL ROLE service_role;
SELECT is((SELECT (a->'analytical_value'->>'canonical_value_text')::numeric FROM jsonb_array_elements(public.certificate_source('f3430000-0000-4000-8000-000000000005','f3430000-0000-4000-8000-000000000008',true)::jsonb->'results') a WHERE a->>'result_id'='f3430000-0000-4000-8000-000000000039'),24.5::numeric,'CALC_TN: certificate uses latest approved computed value');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
