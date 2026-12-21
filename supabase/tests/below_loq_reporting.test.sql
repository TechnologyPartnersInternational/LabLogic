BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(17);
INSERT INTO auth.users(id,email) VALUES ('f2510000-0000-4000-8000-000000000002','loq-2@synthetic.test'),('f2510000-0000-4000-8000-000000000003','loq-3@synthetic.test'),('f2510000-0000-4000-8000-000000000004','loq-4@synthetic.test'),('f2510000-0000-4000-8000-000000000005','loq-5@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f2510000-0000-4000-8000-000000000001','Synthetic LOQ Laboratory','synthetic-loq-lab');
UPDATE public.profiles SET organization_id='f2510000-0000-4000-8000-000000000001',full_name='Synthetic LOQ reviewer' WHERE id IN ('f2510000-0000-4000-8000-000000000002','f2510000-0000-4000-8000-000000000003','f2510000-0000-4000-8000-000000000004','f2510000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f2510000-0000-4000-8000-000000000006','LOQ Wet Chemistry','loq-wet-chemistry','f2510000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f2510000-0000-4000-8000-000000000002','admin',NULL,'f2510000-0000-4000-8000-000000000001'),('f2510000-0000-4000-8000-000000000003','wet_chemistry_analyst','f2510000-0000-4000-8000-000000000006','f2510000-0000-4000-8000-000000000001'),
 ('f2510000-0000-4000-8000-000000000004','lab_supervisor','f2510000-0000-4000-8000-000000000006','f2510000-0000-4000-8000-000000000001'),('f2510000-0000-4000-8000-000000000005','qa_officer',NULL,'f2510000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f2510000-0000-4000-8000-000000000007','Synthetic client','f2510000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f2510000-0000-4000-8000-000000000008','SYN-LOQ','Synthetic reporting','f2510000-0000-4000-8000-000000000007','f2510000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f2510000-0000-4000-8000-000000000009','f2510000-0000-4000-8000-000000000008','SYN-LOQ-1','water',current_date,'f2510000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f2510000-0000-4000-8000-000000000010','SYN-LOQ-M','Synthetic method','Laboratory','f2510000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f2510000-0000-4000-8000-000000000011','Synthetic estimate','SYN-E','wet_chemistry','Synthetic','f2510000-0000-4000-8000-000000000006','f2510000-0000-4000-8000-000000000001'),
 ('f2510000-0000-4000-8000-000000000014','Synthetic conservative','SYN-C','wet_chemistry','Synthetic','f2510000-0000-4000-8000-000000000006','f2510000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,report_below_loq_as,loq_reporting_reference,organization_id) VALUES
 ('f2510000-0000-4000-8000-000000000012','f2510000-0000-4000-8000-000000000011','water','f2510000-0000-4000-8000-000000000010','mg/L',0.1,0.5,3,'qualified_value','Synthetic SOP v1','f2510000-0000-4000-8000-000000000001'),
 ('f2510000-0000-4000-8000-000000000015','f2510000-0000-4000-8000-000000000014','water','f2510000-0000-4000-8000-000000000010','mg/L',0.1,0.5,3,'<LOQ',NULL,'f2510000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl,qualifier) VALUES
 ('f2510000-0000-4000-8000-000000000013','f2510000-0000-4000-8000-000000000009','f2510000-0000-4000-8000-000000000012','f2510000-0000-4000-8000-000000000003','f2510000-0000-4000-8000-000000000001','draft','0.23456',0.23456,'mg/L','mg/L',false,'below_loq'),
 ('f2510000-0000-4000-8000-000000000016','f2510000-0000-4000-8000-000000000009','f2510000-0000-4000-8000-000000000015','f2510000-0000-4000-8000-000000000003','f2510000-0000-4000-8000-000000000001','draft','0.23456',0.23456,'mg/L','mg/L',false,'below_loq');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2510000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($test$ UPDATE public.results SET status='pending_review' WHERE id IN ('f2510000-0000-4000-8000-000000000013','f2510000-0000-4000-8000-000000000016') RETURNING id $test$,'Analyst submits both measured points without replacing estimates');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2510000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($test$ UPDATE public.results SET status='reviewed' WHERE id IN ('f2510000-0000-4000-8000-000000000013','f2510000-0000-4000-8000-000000000016') RETURNING id $test$,'Independent supervisor reviews');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2510000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($test$ UPDATE public.results SET status='approved' WHERE id IN ('f2510000-0000-4000-8000-000000000013','f2510000-0000-4000-8000-000000000016') RETURNING id $test$,'Independent QA approves both reporting modes');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id IN ('f2510000-0000-4000-8000-000000000013','f2510000-0000-4000-8000-000000000016')),2::bigint,'Both approvals retain immutable evidence');
SELECT is((SELECT metadata->>'report_below_loq_as' FROM public.result_approval_snapshots WHERE result_id='f2510000-0000-4000-8000-000000000013'),'qualified_value','Qualified policy captured from authorized catalogue');
SELECT is((SELECT metadata->>'loq_reporting_reference' FROM public.result_approval_snapshots WHERE result_id='f2510000-0000-4000-8000-000000000013'),'Synthetic SOP v1','Documented method reference captured');
SELECT is((SELECT metadata->>'report_below_loq_as' FROM public.result_approval_snapshots WHERE result_id='f2510000-0000-4000-8000-000000000016'),NULL::text,'Conservative policy retains backward compatible snapshot shape');
SELECT is((SELECT analytical_value->>'entered_value' FROM public.result_approval_snapshots WHERE result_id='f2510000-0000-4000-8000-000000000013'),'0.23456','Original measurement preserved exactly');
SELECT is((SELECT (analytical_value->>'canonical_value')::numeric FROM public.result_approval_snapshots WHERE result_id='f2510000-0000-4000-8000-000000000013'),0.23456::numeric,'Canonical value remains unrounded');
SELECT is((SELECT analytical_value->>'qualifier' FROM public.result_approval_snapshots WHERE result_id='f2510000-0000-4000-8000-000000000013'),'below_loq','Estimate qualification survives approval');
SELECT is((SELECT (metadata->>'loq')::numeric FROM public.result_approval_snapshots WHERE result_id='f2510000-0000-4000-8000-000000000013'),0.5::numeric,'Actual method LOQ captured');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2510000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($test$ UPDATE public.parameter_configs SET report_below_loq_as='<LOQ',loq_reporting_reference=NULL WHERE id='f2510000-0000-4000-8000-000000000012' $test$,'23514','Assigned parameter configuration requires a controlled revision','Administrator cannot retrospectively change assigned reporting policy');
SELECT is((SELECT metadata->>'loq_reporting_reference' FROM public.result_approval_snapshots WHERE result_id='f2510000-0000-4000-8000-000000000013'),'Synthetic SOP v1','Failed policy change leaves immutable reference intact');
SELECT lives_ok($test$ SELECT public.release_project_for_actor(auth.uid(),public.get_my_org_id(),'f2510000-0000-4000-8000-000000000008','Synthetic qualified estimate release') $test$,'Release both reporting modes after independent approval');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
CREATE TEMP TABLE qualified_report_manifest AS SELECT public.certificate_source(
 'f2510000-0000-4000-8000-000000000005','f2510000-0000-4000-8000-000000000008',false)::jsonb AS manifest;
SELECT is((SELECT jsonb_array_length(manifest->'results') FROM qualified_report_manifest),2,'Certificate source includes both qualified and conservative results');
SELECT ok((SELECT v->'metadata'->>'report_below_loq_as'='qualified_value'
 AND v->'metadata'->>'loq_reporting_reference'='Synthetic SOP v1'
 AND (v->'metadata'->>'decimal_places')::integer=3
 AND (v->'metadata'->>'mdl')::numeric=0.1 AND (v->'metadata'->>'loq')::numeric=0.5
 AND v->'analytical_value'->>'entered_value'='0.23456'
 AND (v->'analytical_value'->>'canonical_value_text')::numeric=0.23456
 AND v->'analytical_value'->>'qualifier'='below_loq'
 FROM qualified_report_manifest m CROSS JOIN LATERAL jsonb_array_elements(m.manifest->'results') v
 WHERE v->>'result_id'='f2510000-0000-4000-8000-000000000013'),'Issued source retains exact measured point, limits, qualification and approved reporting policy');
SELECT ok((SELECT v->'metadata'->>'report_below_loq_as' IS NULL
 AND v->'metadata'->>'loq_reporting_reference' IS NULL
 AND v->'analytical_value'->>'qualifier'='below_loq'
 AND (v->'analytical_value'->>'canonical_value_text')::numeric=0.23456
 FROM qualified_report_manifest m CROSS JOIN LATERAL jsonb_array_elements(m.manifest->'results') v
 WHERE v->>'result_id'='f2510000-0000-4000-8000-000000000016'),'Conservative result retains raw point without implicitly opting into estimated reporting');
SELECT * FROM finish();
ROLLBACK;
