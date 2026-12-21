BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES ('f3310000-0000-4000-8000-000000000002','alt-hardness-admin@synthetic.test'),('f3310000-0000-4000-8000-000000000003','alt-hardness-analyst@synthetic.test'),('f3310000-0000-4000-8000-000000000004','alt-hardness-supervisor@synthetic.test'),('f3310000-0000-4000-8000-000000000005','alt-hardness-qa@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3310000-0000-4000-8000-000000000001','Hardness synthetic lab','alt-hardness-synthetic-lab');
UPDATE public.profiles SET organization_id='f3310000-0000-4000-8000-000000000001',full_name=CASE id
 WHEN 'f3310000-0000-4000-8000-000000000002' THEN 'Synthetic Release Officer'
 WHEN 'f3310000-0000-4000-8000-000000000003' THEN 'Synthetic Analyst'
 WHEN 'f3310000-0000-4000-8000-000000000004' THEN 'Synthetic Supervisor'
 WHEN 'f3310000-0000-4000-8000-000000000005' THEN 'Synthetic Approving QA'
 END WHERE id IN ('f3310000-0000-4000-8000-000000000002','f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3310000-0000-4000-8000-000000000006','Hardness','alt-hardness-synthetic','f3310000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3310000-0000-4000-8000-000000000002','admin',NULL,'f3310000-0000-4000-8000-000000000001'),('f3310000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3310000-0000-4000-8000-000000000006','f3310000-0000-4000-8000-000000000001'),('f3310000-0000-4000-8000-000000000004','lab_supervisor','f3310000-0000-4000-8000-000000000006','f3310000-0000-4000-8000-000000000001'),('f3310000-0000-4000-8000-000000000005','qa_officer',NULL,'f3310000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3310000-0000-4000-8000-000000000007','Synthetic client','f3310000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id,sampler_name,sampler_company) VALUES ('f3310000-0000-4000-8000-000000000008','HARD-01','Synthetic hardness','f3310000-0000-4000-8000-000000000007','f3310000-0000-4000-8000-000000000001','Synthetic Sampler','Synthetic Sampling Co');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id,sample_type,collection_time,container_type,container_count,sample_condition,preservation_type) VALUES ('f3310000-0000-4000-8000-000000000009','f3310000-0000-4000-8000-000000000008','HARD-S1','surface_water',current_date,'f3310000-0000-4000-8000-000000000001','grab','09:15:00',ARRAY['Glass','Plastic'],2,'{"glass":"seal_broken","plastic":"intact"}'::jsonb,'Ice (4 C)');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3310000-0000-4000-8000-000000000010','HARD-M','Synthetic measured method','EPA','f3310000-0000-4000-8000-000000000001'),('f3310000-0000-4000-8000-000000000011','CALC_TH','Fixed hardness calculation','Laboratory','f3310000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f3310000-0000-4000-8000-000000000012','Calcium','Ca','wet_chemistry','Physico-Chemical','f3310000-0000-4000-8000-000000000006','f3310000-0000-4000-8000-000000000001'),('f3310000-0000-4000-8000-000000000013','Magnesium','Mg','wet_chemistry','Physico-Chemical','f3310000-0000-4000-8000-000000000006','f3310000-0000-4000-8000-000000000001'),('f3310000-0000-4000-8000-000000000014','Total Hardness','TH','wet_chemistry','Physico-Chemical','f3310000-0000-4000-8000-000000000006','f3310000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3310000-0000-4000-8000-000000000015','f3310000-0000-4000-8000-000000000012','surface_water','f3310000-0000-4000-8000-000000000010','mg/L',0.1,0.5,1,'f3310000-0000-4000-8000-000000000001'),('f3310000-0000-4000-8000-000000000016','f3310000-0000-4000-8000-000000000013','surface_water','f3310000-0000-4000-8000-000000000010','mg/L',0.1,0.5,1,'f3310000-0000-4000-8000-000000000001'),('f3310000-0000-4000-8000-000000000017','f3310000-0000-4000-8000-000000000014','surface_water','f3310000-0000-4000-8000-000000000011','mg/L as CaCO3',0,0,1,'f3310000-0000-4000-8000-000000000001');
UPDATE public.parameter_configs SET allowed_units=ARRAY['ug/L'] WHERE id='f3310000-0000-4000-8000-000000000015';
-- An independently configured precision, not the historical fixed hardness setting.
UPDATE public.parameter_configs SET decimal_places=3,significant_figures=4 WHERE id='f3310000-0000-4000-8000-000000000017';
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides) VALUES ('f3310000-0000-4000-8000-000000000001','CALC_TH','Total Hardness','water_quality',true,'{"persist_authorized":1}'::jsonb);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3310000-0000-4000-8000-000000000018','f3310000-0000-4000-8000-000000000009','f3310000-0000-4000-8000-000000000015','f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','draft','40',40,'mg/L','mg/L',false),
 ('f3310000-0000-4000-8000-000000000019','f3310000-0000-4000-8000-000000000009','f3310000-0000-4000-8000-000000000016','f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','draft','12',12,'mg/L','mg/L',false),
 ('f3310000-0000-4000-8000-000000000020','f3310000-0000-4000-8000-000000000009','f3310000-0000-4000-8000-000000000017','f3310000-0000-4000-8000-000000000002','f3310000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
-- Independently measured hardness uses the same parameter but a separate method/configuration.
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3310000-0000-4000-8000-000000000021','f3310000-0000-4000-8000-000000000014','surface_water','f3310000-0000-4000-8000-000000000010','mg/L as CaCO3',0,0,1,'f3310000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3310000-0000-4000-8000-000000000022','f3310000-0000-4000-8000-000000000009','f3310000-0000-4000-8000-000000000021','f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','draft','150',150,'mg/L as CaCO3','mg/L as CaCO3',false);
SELECT ok(NOT has_function_privilege('anon','public.persist_hardness_result(uuid,uuid,timestamptz)','EXECUTE'),'Anonymous calculation denied');
SELECT ok(NOT has_function_privilege('anon','public.persist_calculation_for_actor(uuid,uuid,uuid,uuid,timestamptz)','EXECUTE'),'Anonymous session-bound calculation denied');
SELECT ok(NOT has_function_privilege('anon','public.reopen_approval_for_actor(uuid,uuid,uuid,uuid,timestamptz,timestamptz,text)','EXECUTE'),'Anonymous session-bound correction denied');
SELECT ok(NOT has_table_privilege('authenticated','public.result_calculation_provenance','INSERT'),'Client cannot forge calculation proof');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.persist_hardness_result('f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'))$$,'23514',NULL,'Unapproved measured input withheld');
SELECT throws_ok($$UPDATE public.results SET entered_value='999',canonical_value=999,entered_by='f3310000-0000-4000-8000-000000000003' WHERE id='f3310000-0000-4000-8000-000000000020'$$,'42501',NULL,'Reserved calculation method cannot be manually filled');
SELECT isnt_empty($$UPDATE public.results SET entered_value='40000.001',canonical_value=40.000001,entered_unit='ug/L',draft_edit_reason='Approved alternative unit',draft_edit_number=draft_edit_number+1 WHERE id='f3310000-0000-4000-8000-000000000018' RETURNING id$$,'Assigned analyst saves approved alternative input');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id IN ('f3310000-0000-4000-8000-000000000018','f3310000-0000-4000-8000-000000000019','f3310000-0000-4000-8000-000000000022') RETURNING id$$,'Measured inputs submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id IN ('f3310000-0000-4000-8000-000000000018','f3310000-0000-4000-8000-000000000019','f3310000-0000-4000-8000-000000000022') RETURNING id$$,'Measured inputs reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id IN ('f3310000-0000-4000-8000-000000000018','f3310000-0000-4000-8000-000000000019','f3310000-0000-4000-8000-000000000022') RETURNING id$$,'Measured inputs approved');
SELECT throws_ok($$SELECT public.persist_hardness_result('f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'))$$,'42501',NULL,'QA cannot enter calculated result as analyst');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f3310000-0000-4000-8000-000000000005','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'))$q$,'42501',NULL,'Stale calculation actor denied before write');
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000005','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'))$q$,'42501',NULL,'Stale calculation laboratory denied before write');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
CREATE TEMP TABLE alt_input_snapshot ON COMMIT DROP AS SELECT result_id,approved_at,metadata,analytical_value FROM public.result_approval_snapshots WHERE result_id='f3310000-0000-4000-8000-000000000018';
UPDATE public.result_approval_snapshots SET metadata=metadata-'allowed_units' WHERE result_id='f3310000-0000-4000-8000-000000000018';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'))$q$,'23514',NULL,'Missing immutable alternative authorization rejected');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.result_approval_snapshots a SET metadata=t.metadata,analytical_value=t.analytical_value FROM alt_input_snapshot t WHERE a.result_id=t.result_id AND a.approved_at=t.approved_at;
UPDATE public.result_approval_snapshots SET analytical_value=jsonb_set(analytical_value,'{entered_value}','"40001"'::jsonb) WHERE result_id='f3310000-0000-4000-8000-000000000018';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'))$q$,'23514',NULL,'Inconsistent raw versus canonical reading rejected');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.result_approval_snapshots a SET metadata=t.metadata,analytical_value=t.analytical_value FROM alt_input_snapshot t WHERE a.result_id=t.result_id AND a.approved_at=t.approved_at;
UPDATE public.result_approval_snapshots SET metadata=jsonb_set(metadata,'{allowed_units}','["ug/L as N"]'::jsonb),analytical_value=jsonb_set(analytical_value,'{entered_unit}','"ug/L as N"'::jsonb) WHERE result_id='f3310000-0000-4000-8000-000000000018';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'))$q$,'23514',NULL,'Even listed cross-species basis rejected');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.result_approval_snapshots a SET metadata=t.metadata,analytical_value=t.analytical_value FROM alt_input_snapshot t WHERE a.result_id=t.result_id AND a.approved_at=t.approved_at;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_calculation_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020')),149.296002497::numeric,'Session-bound server persists fixed-factor total hardness');
SELECT is((SELECT canonical_value FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'),149.296002497::numeric,'Authoritative value in ordinary results row');
SELECT ok((SELECT is_calculated AND calculation_provenance_id IS NOT NULL FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'),'Calculation identity and proof stored');
SELECT ok((SELECT formula_version='hardness-v2' AND output_value=149.296002497 AND target_metadata->'config'->>'decimal_places'='3' AND target_metadata->'config'->>'significant_figures'='4' FROM public.result_calculation_provenance WHERE result_id='f3310000-0000-4000-8000-000000000020'),'Exact output and nondefault configured precision retained in new proof');
SELECT is((SELECT jsonb_array_length(input_snapshots) FROM public.result_calculation_provenance WHERE result_id='f3310000-0000-4000-8000-000000000020'),2,'Both measured approval events preserved');
SELECT throws_ok($$UPDATE public.results SET entered_value='1',canonical_value=1 WHERE id='f3310000-0000-4000-8000-000000000020'$$,'42501',NULL,'Direct client cannot edit calculated value');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f3310000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result submitted through normal review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id='f3310000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id='f3310000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result independently approved');
SELECT is((SELECT status FROM public.samples WHERE id='f3310000-0000-4000-8000-000000000009'),'completed'::public.sample_status,'Calculated and measured independent approvals complete sample');
SELECT ok((SELECT (analytical_value->>'is_calculated')::boolean AND analytical_value->>'calculation_provenance_id' IS NOT NULL FROM public.result_approval_snapshots WHERE result_id='f3310000-0000-4000-8000-000000000020'),'Approval snapshot identifies derived result and proof');
SELECT ok((SELECT (analytical_value->>'canonical_value')::numeric=149.296002497 AND metadata->>'decimal_places'='3' AND metadata->>'significant_figures'='4' FROM public.result_approval_snapshots WHERE result_id='f3310000-0000-4000-8000-000000000020'),'Independent approval freezes raw output and reporting precision');
SELECT throws_ok($q$SELECT public.reopen_approval_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000018',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000018'),(SELECT approved_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000018'),'Synthetic correction')$q$,'42501',NULL,'Stale correction actor denied before write');
SELECT throws_ok($q$SELECT public.reopen_approval_for_actor('f3310000-0000-4000-8000-000000000005','f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000018',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000018'),(SELECT approved_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000018'),'Synthetic correction')$q$,'42501',NULL,'Stale correction laboratory denied before write');
SELECT lives_ok($q$SELECT public.reopen_approval_for_actor('f3310000-0000-4000-8000-000000000005','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000018',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000018'),(SELECT approved_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000018'),'Synthetic correction')$q$,'Session-bound QA reopens measured input');
SELECT is((SELECT status FROM public.samples WHERE id='f3310000-0000-4000-8000-000000000009'),'in_progress'::public.sample_status,'Correction atomically removes completed sample status');
SELECT ok((SELECT status='draft' AND entered_value IS NULL AND canonical_value IS NULL AND calculation_provenance_id IS NULL FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'),'Dependent output invalidated atomically');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f3310000-0000-4000-8000-000000000020'),1::bigint,'Original calculation approval retained');
SELECT ok((SELECT status='approved' AND canonical_value=150 AND is_calculated IS FALSE AND calculation_provenance_id IS NULL FROM public.results WHERE id='f3310000-0000-4000-8000-000000000022'),'Measured hardness remains independently approved during calculation invalidation');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.release_project('f3310000-0000-4000-8000-000000000008')$$,'23514',NULL,'Invalidated result blocks release');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.persist_hardness_result('f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020'))$$,'23514',NULL,'Cannot recompute from unapproved revision');
SELECT isnt_empty($$UPDATE public.results SET entered_value='50000',canonical_value=50,entered_unit='ug/L',draft_edit_reason='Synthetic calcium correction',draft_edit_number=draft_edit_number+1 WHERE id='f3310000-0000-4000-8000-000000000018' RETURNING id$$,'Correct calcium measurement');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f3310000-0000-4000-8000-000000000018' RETURNING id$$,'Resubmit calcium');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id='f3310000-0000-4000-8000-000000000018' RETURNING id$$,'Review correction');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id='f3310000-0000-4000-8000-000000000018' RETURNING id$$,'Approve corrected calcium');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_calculation_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3310000-0000-4000-8000-000000000020')),174.266::numeric,'Session-bound calculation uses corrected independently approved input');
SELECT is((SELECT count(*) FROM public.result_calculation_provenance WHERE result_id='f3310000-0000-4000-8000-000000000020'),2::bigint,'Original and recomputed proofs retained');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f3310000-0000-4000-8000-000000000020' RETURNING id$$,'Submit recomputed hardness');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id='f3310000-0000-4000-8000-000000000020' RETURNING id$$,'Review recomputed hardness');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id='f3310000-0000-4000-8000-000000000020' RETURNING id$$,'Approve recomputed hardness');
SELECT is((SELECT status FROM public.samples WHERE id='f3310000-0000-4000-8000-000000000009'),'completed'::public.sample_status,'Independent reapproval restores completed status');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT ok((SELECT count(*)=2 AND count(*) FILTER (WHERE i->'analytical_value'->>'entered_value'='40000.001' AND i->'analytical_value'->>'entered_unit'='ug/L' AND (i->'analytical_value'->>'canonical_value')::numeric=40.000001)=1 AND count(*) FILTER (WHERE i->'analytical_value'->>'entered_value'='50000' AND i->'analytical_value'->>'entered_unit'='ug/L' AND (i->'analytical_value'->>'canonical_value')::numeric=50)=1 FROM public.result_calculation_provenance p CROSS JOIN LATERAL jsonb_array_elements(p.input_snapshots) i WHERE p.result_id='f3310000-0000-4000-8000-000000000020' AND i->>'element'='Ca'),'Original and corrected alternative-unit inputs retained in distinct proofs');
SELECT * FROM finish();
ROLLBACK;
