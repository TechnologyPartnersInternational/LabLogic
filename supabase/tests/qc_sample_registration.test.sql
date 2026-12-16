BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(50);

INSERT INTO auth.users(id,email) VALUES ('f2300000-0000-4000-8000-000000000002','admin@qc-samples.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f2300000-0000-4000-8000-000000000001','QC Laboratory','qc-samples-lab');
UPDATE public.profiles SET organization_id='f2300000-0000-4000-8000-000000000001' WHERE id='f2300000-0000-4000-8000-000000000002';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f2300000-0000-4000-8000-000000000002','admin','f2300000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f2300000-0000-4000-8000-000000000003','QC Client','f2300000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f2300000-0000-4000-8000-000000000004','QC-TEST','QC Test','f2300000-0000-4000-8000-000000000003','f2300000-0000-4000-8000-000000000001');

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000002","role":"authenticated"}';

SELECT lives_ok($$
  INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id,sample_type)
  SELECT 'f2300000-0000-4000-8000-000000000004','QC-'||code,'water',current_date,
    'f2300000-0000-4000-8000-000000000001',code
  FROM unnest(ARRAY['grab','composite','CS','FB','TB','EB','DUP','MS','MSD']) AS codes(code)
$$,'Admin can register ordinary and all supported QC sample types');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f2300000-0000-4000-8000-000000000004'),9::bigint,'All nine types persist');
SELECT is((SELECT sample_type FROM public.samples WHERE project_id='f2300000-0000-4000-8000-000000000004' AND sample_id='QC-DUP'),'DUP','Duplicate classification is retained');
SELECT throws_ok($$
  INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id,sample_type)
  VALUES ('f2300000-0000-4000-8000-000000000004','QC-invalid','water',current_date,'f2300000-0000-4000-8000-000000000001','qc')
$$,'23514',NULL,'Unclassified QC sample is refused');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f2300000-0000-4000-8000-000000000004'),9::bigint,'Invalid classification does not create a sample');
SELECT lives_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),NULL,(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'Synthetic recorded duplicate') $test$,'Admin records explicit duplicate pair');
SELECT is((SELECT qc_parent_sample_id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'Native sample reference persisted');
SELECT is((SELECT qc_paired_by FROM public.samples WHERE sample_id='QC-DUP'),'f2300000-0000-4000-8000-000000000002'::uuid,'Actor is bound to authenticated user');
SELECT throws_ok($test$ UPDATE public.samples SET qc_pair_reason='Forged' WHERE sample_id='QC-DUP' $test$,
 '42501','Use the controlled QC pairing operation','Direct metadata forgery refused');
SELECT throws_ok($test$ UPDATE public.samples SET sample_type='CS' WHERE sample_id='QC-grab' $test$,
 '23514','Remove the QC relationship before changing sample context','Native classification cannot silently invalidate a pair');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),NULL,(SELECT id FROM public.samples WHERE sample_id='QC-composite'),'Stale edit') $test$,
 'PT409','QC relationship changed; refresh and retry','Stale pair editor refused');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),NULL,(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),'Invalid QC parent') $test$,
 '23514','Select an ordinary sample from the same laboratory, project and matrix','QC specimen cannot be native parent');
SELECT is((SELECT count(*) FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'))),0::bigint,'No results cannot imply QC pass');

SELECT ok(NOT has_function_privilege('anon','public.set_qc_parent_sample_at_revision(uuid,uuid,uuid,uuid,timestamptz,uuid,text)','EXECUTE'),'Anonymous revision-bound pairing denied');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample_at_revision('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'2000-01-01'::timestamptz,(SELECT id FROM public.samples WHERE sample_id='QC-composite'),'Stale pair revision') $test$,'PT409','QC relationship revision changed; refresh and retry','Same parent but stale pairing revision refused');
SELECT lives_ok($test$ SELECT public.set_qc_parent_sample_at_revision('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),NULL,NULL,(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'Synthetic spike relationship') $test$,'Current unpaired revision can be recorded');
-- Independent identities and real approval snapshots for an explicit pair.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO auth.users(id,email) VALUES ('f2300000-0000-4000-8000-000000000010','qc-analyst@synthetic.test'),('f2300000-0000-4000-8000-000000000011','qc-supervisor@synthetic.test'),('f2300000-0000-4000-8000-000000000012','qc-qa@synthetic.test');
UPDATE public.profiles SET organization_id='f2300000-0000-4000-8000-000000000001',full_name='Synthetic QC staff' WHERE id IN ('f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000011','f2300000-0000-4000-8000-000000000012');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f2300000-0000-4000-8000-000000000013','QC Wet Chemistry','qc-wet-chemistry','f2300000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f2300000-0000-4000-8000-000000000010','wet_chemistry_analyst','f2300000-0000-4000-8000-000000000013','f2300000-0000-4000-8000-000000000001'),
 ('f2300000-0000-4000-8000-000000000011','lab_supervisor','f2300000-0000-4000-8000-000000000013','f2300000-0000-4000-8000-000000000001'),
 ('f2300000-0000-4000-8000-000000000012','qa_officer',NULL,'f2300000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f2300000-0000-4000-8000-000000000014','SYN-QC','Synthetic QC method','Laboratory','f2300000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f2300000-0000-4000-8000-000000000015','Calcium','Ca','wet_chemistry','Synthetic QC','f2300000-0000-4000-8000-000000000013','f2300000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000015','water','f2300000-0000-4000-8000-000000000014','mg/L',0.1,0.5,1,'f2300000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl,batch_id)
 VALUES ('f2300000-0000-4000-8000-000000000017',(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','40',40,'mg/L','mg/L',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000018',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','44',44,'mg/L','mg/L',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000019',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','0.7',0.7,'mg/L','mg/L',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000020',(SELECT id FROM public.samples WHERE sample_id='QC-TB'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','0.8',0.8,'mg/L','mg/L',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000021',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','50',50,'mg/L','mg/L',false,'SYN-QC-BATCH');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000010","role":"authenticated"}';
SELECT throws_ok($test$ SELECT * FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP')) $test$,'42501','Authorized laboratory QC reviewer required','Analyst-only caller cannot retrieve QA comparison');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),NULL,(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'Unauthorized link') $test$,'42501','Authorized laboratory registration role required','Analyst-only pairing refused');
SELECT throws_ok($test$ SELECT * FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'FB') $test$,'42501','Authorized laboratory QC reviewer required','Analyst-only caller cannot retrieve blank review evidence');
SELECT isnt_empty($test$ UPDATE public.results SET status='pending_review' WHERE id IN ('f2300000-0000-4000-8000-000000000017','f2300000-0000-4000-8000-000000000018','f2300000-0000-4000-8000-000000000019','f2300000-0000-4000-8000-000000000021') RETURNING id $test$,'Actual measured pair submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000011","role":"authenticated"}';
SELECT isnt_empty($test$ UPDATE public.results SET status='reviewed' WHERE id IN ('f2300000-0000-4000-8000-000000000017','f2300000-0000-4000-8000-000000000018','f2300000-0000-4000-8000-000000000019','f2300000-0000-4000-8000-000000000021') RETURNING id $test$,'Independent supervisor review');
SELECT is((SELECT rpd_percent FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000011','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'))),NULL::numeric,'Reviewed but unapproved pair is withheld');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000012","role":"authenticated"}';
SELECT isnt_empty($test$ UPDATE public.results SET status='approved' WHERE id IN ('f2300000-0000-4000-8000-000000000017','f2300000-0000-4000-8000-000000000018','f2300000-0000-4000-8000-000000000019','f2300000-0000-4000-8000-000000000021') RETURNING id $test$,'Actual independent QA approval');
SELECT ok(NOT has_function_privilege('anon','public.get_blank_qc_evidence(uuid,uuid,uuid,text)','EXECUTE'),'Anonymous blank evidence denied');
SELECT ok(NOT has_function_privilege('anon','public.get_matrix_spike_qc_evidence(uuid,uuid,uuid,uuid,timestamptz)','EXECUTE'),'Anonymous spike evidence denied');
SELECT is((SELECT native_value FROM public.get_matrix_spike_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'))),40::numeric,'Approved native spike evidence');
SELECT is((SELECT spike_value FROM public.get_matrix_spike_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'))),50::numeric,'Approved fortified sample evidence');
SELECT is((SELECT assessment FROM public.get_matrix_spike_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'))),'Comparable quantified evidence; added concentration required','No recovery acceptance inferred');
SELECT throws_ok($test$ SELECT * FROM public.get_matrix_spike_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-composite'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS')) $test$,'PT409','Matrix spike relationship revision changed; refresh and retry','Wrong parent revision refused');

SELECT is((SELECT quantified_value FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'FB')),0.7::numeric,'QA sees the independently approved measured field blank');
SELECT is((SELECT assessment FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'FB')), 'Not assessed: approved blank limit not configured','Quantified blank never implies acceptance');
SELECT is((SELECT quantified_value FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-TB'),'TB')),NULL::numeric,'Draft blank value is not disclosed as approved evidence');
SELECT is((SELECT count(*) FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-EB'),'EB')),0::bigint,'Empty blank has no evidence');
SELECT throws_ok($test$ SELECT * FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'TB') $test$,'42501','Laboratory blank unavailable or classification changed','Stale blank classification is rejected');
SELECT throws_ok($test$ SELECT * FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'FB') $test$,'42501','Authorized laboratory QC reviewer required','Different confirmed actor cannot use the blank RPC');
SELECT is((SELECT batch_id FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'FB')), 'SYN-QC-BATCH','Recorded analytical batch accompanies the measured evidence');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id IN ('f2300000-0000-4000-8000-000000000017','f2300000-0000-4000-8000-000000000018')),2::bigint,'Both approval snapshots exist');
SELECT is((SELECT rpd_percent FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'))),9.5238::numeric,'Approved 40 and 44 mg/L pair gives 9.5238 percent RPD');
SELECT is((SELECT rpd_percent FROM public.get_duplicate_qc_comparison_at_pair('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-DUP'))),9.5238::numeric,'QA-only comparison is bound to the actual pair revision');
SELECT throws_ok($test$ SELECT * FROM public.get_duplicate_qc_comparison_at_pair('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-composite'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-DUP')) $test$,'PT409','QC relationship revision changed; refresh and retry','Comparison cannot silently use a different parent');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample_at_revision('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-DUP'),NULL,'Unauthorized removal') $test$,'42501','Authorized laboratory registration role required','QA-only role cannot mutate revision-bound pair');
SELECT is((SELECT assessment FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'))),'Not assessed: approved acceptance limit not configured','No invented QC acceptance limit');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),NULL,'Unauthorized removal') $test$,'42501','Authorized laboratory registration role required','QA-only reviewer cannot alter sample pairing');
SELECT lives_ok($test$ SELECT public.reopen_approved_result('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000017',(SELECT updated_at FROM public.results WHERE id='f2300000-0000-4000-8000-000000000017'),(SELECT approved_at FROM public.results WHERE id='f2300000-0000-4000-8000-000000000017'),'Synthetic QC correction') $test$,'Controlled source correction');
SELECT is((SELECT rpd_percent FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'))),NULL::numeric,'Superseded approval is not used for RPD');
SELECT is((SELECT spike_value FROM public.get_matrix_spike_qc_evidence('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'))),NULL::numeric,'Superseded native approval also invalidates recovery evidence');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is((SELECT jsonb_array_length((public.export_laboratory_records()::jsonb)->'samples')),9,'Archive still retains all synthetic sample records');
SELECT ok(EXISTS(SELECT 1 FROM jsonb_array_elements((public.export_laboratory_records()::jsonb)->'samples') AS j(v)
 WHERE j.v->>'sample_id'='QC-DUP' AND j.v->>'qc_parent_sample_id' IS NOT NULL),'Operational archive retains explicit QC linkage');

SELECT lives_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),NULL,'Synthetic documented removal') $test$,'Pair removal records reason');
SELECT is((SELECT qc_pair_reason FROM public.samples WHERE sample_id='QC-DUP'),'Synthetic documented removal','Removal evidence retained');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;

