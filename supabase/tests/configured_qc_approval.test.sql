BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(51);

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
  SELECT 'f2300000-0000-4000-8000-000000000004','QC-'||code,'soil',current_date,
    'f2300000-0000-4000-8000-000000000001',code
  FROM unnest(ARRAY['grab','composite','CS','FB','TB','EB','DUP','MS','MSD']) AS codes(code)
$$,'Admin can register ordinary and all supported QC sample types');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f2300000-0000-4000-8000-000000000004'),9::bigint,'All nine types persist');
SELECT is((SELECT sample_type FROM public.samples WHERE project_id='f2300000-0000-4000-8000-000000000004' AND sample_id='QC-DUP'),'DUP','Duplicate classification is retained');
SELECT throws_ok($$
  INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id,sample_type)
  VALUES ('f2300000-0000-4000-8000-000000000004','QC-invalid','soil',current_date,'f2300000-0000-4000-8000-000000000001','qc')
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
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,allowed_units,mdl,loq,decimal_places,qc_field_blank_max,qc_trip_blank_max,qc_duplicate_max_rpd,qc_spike_min_recovery,qc_spike_max_recovery,qc_limit_reference,qc_block_on_failure,organization_id) VALUES
 ('f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000015','soil','f2300000-0000-4000-8000-000000000014','mg/kg',ARRAY['ug/kg'],0.1,0.5,1,0.7,0.79,9.5238,90,110,'Synthetic QC SOP v1',true,'f2300000-0000-4000-8000-000000000001');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET canonical_unit='ppm',allowed_units=NULL WHERE id='f2300000-0000-4000-8000-000000000016' $test$,'23514',NULL,'Unsupported ambiguous unit cannot be configured for mandatory spike blocking');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl,batch_id)
 VALUES ('f2300000-0000-4000-8000-000000000017',(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','40',40,'mg/kg','mg/kg',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000018',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','44',44,'mg/kg','mg/kg',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000019',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','0.7',0.7,'mg/kg','mg/kg',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000020',(SELECT id FROM public.samples WHERE sample_id='QC-TB'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','0.8',0.8,'mg/kg','mg/kg',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000021',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','50000',50,'ug/kg','mg/kg',false,'SYN-QC-BATCH');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000010","role":"authenticated"}';
SELECT throws_ok($test$ SELECT * FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP')) $test$,'42501','Authorized laboratory QC reviewer required','Analyst-only caller cannot retrieve QA comparison');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),NULL,(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'Unauthorized link') $test$,'42501','Authorized laboratory registration role required','Analyst-only pairing refused');
SELECT throws_ok($test$ SELECT * FROM public.get_blank_qc_evidence('f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-FB'),'FB') $test$,'42501','Authorized laboratory QC reviewer required','Analyst-only caller cannot retrieve blank review evidence');
SELECT isnt_empty($test$ UPDATE public.results SET status='pending_review' WHERE id IN ('f2300000-0000-4000-8000-000000000017','f2300000-0000-4000-8000-000000000018','f2300000-0000-4000-8000-000000000019','f2300000-0000-4000-8000-000000000020','f2300000-0000-4000-8000-000000000021') RETURNING id $test$,'Actual measured pair submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000011","role":"authenticated"}';
SELECT isnt_empty($test$ UPDATE public.results SET status='reviewed' WHERE id IN ('f2300000-0000-4000-8000-000000000017','f2300000-0000-4000-8000-000000000018','f2300000-0000-4000-8000-000000000019','f2300000-0000-4000-8000-000000000020','f2300000-0000-4000-8000-000000000021') RETURNING id $test$,'Independent supervisor review');
SELECT is((SELECT rpd_percent FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000011','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'))),NULL::numeric,'Reviewed but unapproved pair is withheld');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000012","role":"authenticated"}';
SELECT throws_ok($test$ UPDATE public.results SET status='approved' WHERE id IN ('f2300000-0000-4000-8000-000000000017','f2300000-0000-4000-8000-000000000018','f2300000-0000-4000-8000-000000000019','f2300000-0000-4000-8000-000000000020','f2300000-0000-4000-8000-000000000021') $test$,'23514','Configured QC failure blocks batch approval','Mixed approval containing a newly confirmed failed blank is refused atomically');
SELECT is((SELECT count(*) FROM public.results WHERE status='approved' AND organization_id='f2300000-0000-4000-8000-000000000001'),0::bigint,'No approval survived refused batch');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE organization_id='f2300000-0000-4000-8000-000000000001'),0::bigint,'No immutable approval evidence survived rollback');
SELECT isnt_empty($test$ UPDATE public.results SET status='approved' WHERE id IN ('f2300000-0000-4000-8000-000000000017','f2300000-0000-4000-8000-000000000018','f2300000-0000-4000-8000-000000000019','f2300000-0000-4000-8000-000000000021') RETURNING id $test$,'Paired native and QC source approval can establish duplicate and spike evidence');
SELECT isnt_empty($test$ UPDATE public.results SET status='approved' WHERE id='f2300000-0000-4000-8000-000000000020' RETURNING id $test$,'Failed blank itself can be approved as analytical evidence');
SELECT is((SELECT metadata->'qc_limits'->>'block_on_failure' FROM public.result_approval_snapshots WHERE result_id='f2300000-0000-4000-8000-000000000017'),'true','Opt-in policy snapshotted');
SELECT ok(NOT has_function_privilege('authenticated','public.project_configured_qc_blockers(uuid,uuid)','EXECUTE'),'Internal QC blocker lookup is not exposed as an RPC');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.project_configured_qc_blockers('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000001') WHERE outcome='fail'),2::bigint,'Confirmed failing blank and duplicate are identified');
SELECT is((SELECT count(*) FROM public.project_configured_qc_blockers('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000001') WHERE outcome='not_assessed'),1::bigint,'Missing spike dose is not inferred to pass');
-- Add two routine candidates, with identical method but different analytical batches.
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000002","role":"authenticated"}';
INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id,sample_type)
 VALUES ('f2300000-0000-4000-8000-000000000004','QC-other','soil',current_date,'f2300000-0000-4000-8000-000000000001','composite');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl,batch_id)
 VALUES ('f2300000-0000-4000-8000-000000000022',(SELECT id FROM public.samples WHERE sample_id='QC-composite'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','40',40,'mg/kg','mg/kg',false,'SYN-QC-BATCH'),
 ('f2300000-0000-4000-8000-000000000023',(SELECT id FROM public.samples WHERE sample_id='QC-other'),'f2300000-0000-4000-8000-000000000016','f2300000-0000-4000-8000-000000000010','f2300000-0000-4000-8000-000000000001','draft','40',40,'mg/kg','mg/kg',false,'OTHER-BATCH');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000010","role":"authenticated"}';
SELECT isnt_empty($test$ UPDATE public.results SET status='pending_review' WHERE id IN ('f2300000-0000-4000-8000-000000000022','f2300000-0000-4000-8000-000000000023') RETURNING id $test$,'Routine candidates submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000011","role":"authenticated"}';
SELECT isnt_empty($test$ UPDATE public.results SET status='reviewed' WHERE id IN ('f2300000-0000-4000-8000-000000000022','f2300000-0000-4000-8000-000000000023') RETURNING id $test$,'Routine candidates independently reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000012","role":"authenticated"}';
SELECT throws_ok($test$ UPDATE public.results SET status='approved' WHERE id='f2300000-0000-4000-8000-000000000022' $test$,'23514','Configured QC failure blocks batch approval','Ordinary result in failed batch refused');
SELECT isnt_empty($test$ UPDATE public.results SET status='approved' WHERE id='f2300000-0000-4000-8000-000000000023' RETURNING id $test$,'Same method in unrelated analytical batch can be approved');
SELECT is((SELECT status::text FROM public.results WHERE id='f2300000-0000-4000-8000-000000000022'),'reviewed','Blocked result retains reviewed status');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f2300000-0000-4000-8000-000000000022'),0::bigint,'Blocked approval has no snapshot');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT is((SELECT all_approved FROM public.project_release_evidence_for_scope('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000001',ARRAY[(SELECT id FROM public.samples WHERE sample_id='QC-grab')])),false,'Independently approved native specimen cannot be issued in a partial report with failed associated QC');
SELECT is((SELECT all_approved FROM public.project_release_evidence_for_scope('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000001',ARRAY[(SELECT id FROM public.samples WHERE sample_id='QC-other')])),true,'Unrelated approved analytical batch remains eligible for scoped report');
SELECT is((SELECT count(*) FROM public.project_configured_qc_blockers('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000001') WHERE outcome='fail'),2::bigint,'Internal issuance path checks exact blockers without a client JWT');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000012","role":"authenticated"}';
SELECT lives_ok($test$ SELECT public.record_spike_qc_assessment('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'),'f2300000-0000-4000-8000-000000000016',(SELECT source_revisions FROM public.get_recorded_spike_qc_assessment('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'))),NULL,'10','mg/kg','Synthetic preparation evidence') $test$,'Independent QA records documented dose and assessment');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.project_configured_qc_blockers('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000001') WHERE outcome='not_assessed'),0::bigint,'Recorded passing soil spike satisfies the missing-evidence gate');
SELECT ok((SELECT recovery_percent=100 AND native_value=40 AND spike_value=50 AND unit='mg/kg' AND assessment='pass' FROM public.qc_spike_assessments WHERE organization_id='f2300000-0000-4000-8000-000000000001'),'Exact approved alternate-unit soil spike is assessed in canonical mg/kg');
SET LOCAL ROLE authenticated;
SELECT lives_ok($test$ SELECT public.record_spike_qc_assessment('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'),'f2300000-0000-4000-8000-000000000016',(SELECT source_revisions FROM public.get_recorded_spike_qc_assessment('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'))),(SELECT recorded_id FROM public.get_recorded_spike_qc_assessment('f2300000-0000-4000-8000-000000000012','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),(SELECT qc_paired_at FROM public.samples WHERE sample_id='QC-MS'))),'8','mg/kg','Synthetic preparation evidence') $test$,'Controlled dose correction appends history');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.project_configured_qc_blockers('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000001') WHERE outcome='fail'),3::bigint,'Superseding failed spike is included with failing blank and duplicate');
SET LOCAL TIME ZONE 'America/Chicago';
SELECT is((SELECT count(*) FROM public.project_configured_qc_blockers('f2300000-0000-4000-8000-000000000004','f2300000-0000-4000-8000-000000000001') WHERE outcome='fail'),3::bigint,'Assessment revision matching is independent of session timezone');
SET LOCAL ROLE authenticated;
SELECT throws_ok($test$ SELECT public.export_laboratory_records() $test$,'42501','Laboratory administrator access required','QA-only actor cannot export bulk laboratory evidence');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is(jsonb_array_length(public.export_laboratory_records()::jsonb->'qc_spike_assessments'),2,'Tenant archive retains both immutable spike assessment revisions');
SELECT is((public.export_laboratory_archive_page('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001','qc_spike_assessments',NULL,1)::jsonb->>'total_count')::int,2,'Paged export counts both revisions');
SELECT throws_ok($test$ SELECT public.export_laboratory_archive_page('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000099','qc_spike_assessments',NULL,1) $test$,'42501','Laboratory administrator access required','Wrong tenant cannot retrieve QC assessment export');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
