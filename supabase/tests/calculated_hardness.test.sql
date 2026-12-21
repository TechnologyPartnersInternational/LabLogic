BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES ('f3300000-0000-4000-8000-000000000002','hardness-admin@synthetic.test'),('f3300000-0000-4000-8000-000000000003','hardness-analyst@synthetic.test'),('f3300000-0000-4000-8000-000000000004','hardness-supervisor@synthetic.test'),('f3300000-0000-4000-8000-000000000005','hardness-qa@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3300000-0000-4000-8000-000000000001','Hardness synthetic lab','hardness-synthetic-lab');
UPDATE public.profiles SET organization_id='f3300000-0000-4000-8000-000000000001',full_name=CASE id
 WHEN 'f3300000-0000-4000-8000-000000000002' THEN 'Synthetic Release Officer'
 WHEN 'f3300000-0000-4000-8000-000000000003' THEN 'Synthetic Analyst'
 WHEN 'f3300000-0000-4000-8000-000000000004' THEN 'Synthetic Supervisor'
 WHEN 'f3300000-0000-4000-8000-000000000005' THEN 'Synthetic Approving QA'
 END WHERE id IN ('f3300000-0000-4000-8000-000000000002','f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000004','f3300000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3300000-0000-4000-8000-000000000006','Hardness','hardness-synthetic','f3300000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000002','admin',NULL,'f3300000-0000-4000-8000-000000000001'),('f3300000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3300000-0000-4000-8000-000000000006','f3300000-0000-4000-8000-000000000001'),('f3300000-0000-4000-8000-000000000004','lab_supervisor','f3300000-0000-4000-8000-000000000006','f3300000-0000-4000-8000-000000000001'),('f3300000-0000-4000-8000-000000000005','qa_officer',NULL,'f3300000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3300000-0000-4000-8000-000000000007','Synthetic client','f3300000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id,sampler_name,sampler_company) VALUES ('f3300000-0000-4000-8000-000000000008','HARD-01','Synthetic hardness','f3300000-0000-4000-8000-000000000007','f3300000-0000-4000-8000-000000000001','Synthetic Sampler','Synthetic Sampling Co');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id,sample_type,collection_time,container_type,container_count,sample_condition,preservation_type) VALUES ('f3300000-0000-4000-8000-000000000009','f3300000-0000-4000-8000-000000000008','HARD-S1','surface_water',current_date,'f3300000-0000-4000-8000-000000000001','grab','09:15:00',ARRAY['Glass','Plastic'],2,'{"glass":"seal_broken","plastic":"intact"}'::jsonb,'Ice (4 C)');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3300000-0000-4000-8000-000000000010','HARD-M','Synthetic measured method','EPA','f3300000-0000-4000-8000-000000000001'),('f3300000-0000-4000-8000-000000000011','CALC_TH','Fixed hardness calculation','Laboratory','f3300000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000012','Calcium','Ca','wet_chemistry','Physico-Chemical','f3300000-0000-4000-8000-000000000006','f3300000-0000-4000-8000-000000000001'),('f3300000-0000-4000-8000-000000000013','Magnesium','Mg','wet_chemistry','Physico-Chemical','f3300000-0000-4000-8000-000000000006','f3300000-0000-4000-8000-000000000001'),('f3300000-0000-4000-8000-000000000014','Total Hardness','TH','wet_chemistry','Physico-Chemical','f3300000-0000-4000-8000-000000000006','f3300000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000015','f3300000-0000-4000-8000-000000000012','surface_water','f3300000-0000-4000-8000-000000000010','mg/L',0.1,0.5,1,'f3300000-0000-4000-8000-000000000001'),('f3300000-0000-4000-8000-000000000016','f3300000-0000-4000-8000-000000000013','surface_water','f3300000-0000-4000-8000-000000000010','mg/L',0.1,0.5,1,'f3300000-0000-4000-8000-000000000001'),('f3300000-0000-4000-8000-000000000017','f3300000-0000-4000-8000-000000000014','surface_water','f3300000-0000-4000-8000-000000000011','mg/L as CaCO3',0,0,1,'f3300000-0000-4000-8000-000000000001');
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides) VALUES ('f3300000-0000-4000-8000-000000000001','CALC_TH','Total Hardness','water_quality',true,'{"persist_authorized":1}'::jsonb);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3300000-0000-4000-8000-000000000018','f3300000-0000-4000-8000-000000000009','f3300000-0000-4000-8000-000000000015','f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000001','draft','40',40,'mg/L','mg/L',false),
 ('f3300000-0000-4000-8000-000000000019','f3300000-0000-4000-8000-000000000009','f3300000-0000-4000-8000-000000000016','f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000001','draft','12',12,'mg/L','mg/L',false),
 ('f3300000-0000-4000-8000-000000000020','f3300000-0000-4000-8000-000000000009','f3300000-0000-4000-8000-000000000017','f3300000-0000-4000-8000-000000000002','f3300000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
-- Independently measured hardness uses the same parameter but a separate method/configuration.
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000021','f3300000-0000-4000-8000-000000000014','surface_water','f3300000-0000-4000-8000-000000000010','mg/L as CaCO3',0,0,1,'f3300000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f3300000-0000-4000-8000-000000000022','f3300000-0000-4000-8000-000000000009','f3300000-0000-4000-8000-000000000021','f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000001','draft','150',150,'mg/L as CaCO3','mg/L as CaCO3',false);
SELECT ok(NOT has_function_privilege('anon','public.persist_hardness_result(uuid,uuid,timestamptz)','EXECUTE'),'Anonymous calculation denied');
SELECT ok(NOT has_function_privilege('anon','public.persist_calculation_for_actor(uuid,uuid,uuid,uuid,timestamptz)','EXECUTE'),'Anonymous session-bound calculation denied');
SELECT ok(NOT has_function_privilege('anon','public.reopen_approval_for_actor(uuid,uuid,uuid,uuid,timestamptz,timestamptz,text)','EXECUTE'),'Anonymous session-bound correction denied');
SELECT ok(NOT has_table_privilege('authenticated','public.result_calculation_provenance','INSERT'),'Client cannot forge calculation proof');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.persist_hardness_result('f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020'))$$,'23514',NULL,'Unapproved measured input withheld');
SELECT throws_ok($$UPDATE public.results SET entered_value='999',canonical_value=999,entered_by='f3300000-0000-4000-8000-000000000003' WHERE id='f3300000-0000-4000-8000-000000000020'$$,'42501',NULL,'Reserved calculation method cannot be manually filled');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id IN ('f3300000-0000-4000-8000-000000000018','f3300000-0000-4000-8000-000000000019','f3300000-0000-4000-8000-000000000022') RETURNING id$$,'Measured inputs submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id IN ('f3300000-0000-4000-8000-000000000018','f3300000-0000-4000-8000-000000000019','f3300000-0000-4000-8000-000000000022') RETURNING id$$,'Measured inputs reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id IN ('f3300000-0000-4000-8000-000000000018','f3300000-0000-4000-8000-000000000019','f3300000-0000-4000-8000-000000000022') RETURNING id$$,'Measured inputs approved');
SELECT throws_ok($$SELECT public.persist_hardness_result('f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020'))$$,'42501',NULL,'QA cannot enter calculated result as analyst');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000001','f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020'))$q$,'42501',NULL,'Stale calculation actor denied before write');
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020'))$q$,'42501',NULL,'Stale calculation laboratory denied before write');
SELECT is(public.persist_calculation_for_actor('f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000001','f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020')),149.296::numeric,'Session-bound server persists fixed-factor total hardness');
SELECT is((SELECT canonical_value FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020'),149.296::numeric,'Authoritative value in ordinary results row');
SELECT ok((SELECT is_calculated AND calculation_provenance_id IS NOT NULL FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020'),'Calculation identity and proof stored');
SELECT is((SELECT jsonb_array_length(input_snapshots) FROM public.result_calculation_provenance WHERE result_id='f3300000-0000-4000-8000-000000000020'),2,'Both measured approval events preserved');
SELECT throws_ok($$UPDATE public.results SET entered_value='1',canonical_value=1 WHERE id='f3300000-0000-4000-8000-000000000020'$$,'42501',NULL,'Direct client cannot edit calculated value');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f3300000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result submitted through normal review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id='f3300000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id='f3300000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result independently approved');
SELECT is((SELECT status FROM public.samples WHERE id='f3300000-0000-4000-8000-000000000009'),'completed'::public.sample_status,'Calculated and measured independent approvals complete sample');
SELECT ok((SELECT (analytical_value->>'is_calculated')::boolean AND analytical_value->>'calculation_provenance_id' IS NOT NULL FROM public.result_approval_snapshots WHERE result_id='f3300000-0000-4000-8000-000000000020'),'Approval snapshot identifies derived result and proof');
SELECT throws_ok($q$SELECT public.reopen_approval_for_actor('f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000001','f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000018',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000018'),(SELECT approved_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000018'),'Synthetic correction')$q$,'42501',NULL,'Stale correction actor denied before write');
SELECT throws_ok($q$SELECT public.reopen_approval_for_actor('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000018',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000018'),(SELECT approved_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000018'),'Synthetic correction')$q$,'42501',NULL,'Stale correction laboratory denied before write');
SELECT lives_ok($q$SELECT public.reopen_approval_for_actor('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000001','f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000018',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000018'),(SELECT approved_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000018'),'Synthetic correction')$q$,'Session-bound QA reopens measured input');
SELECT is((SELECT status FROM public.samples WHERE id='f3300000-0000-4000-8000-000000000009'),'in_progress'::public.sample_status,'Correction atomically removes completed sample status');
SELECT ok((SELECT status='draft' AND entered_value IS NULL AND canonical_value IS NULL AND calculation_provenance_id IS NULL FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020'),'Dependent output invalidated atomically');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f3300000-0000-4000-8000-000000000020'),1::bigint,'Original calculation approval retained');
SELECT ok((SELECT status='approved' AND canonical_value=150 AND is_calculated IS FALSE AND calculation_provenance_id IS NULL FROM public.results WHERE id='f3300000-0000-4000-8000-000000000022'),'Measured hardness remains independently approved during calculation invalidation');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.release_project('f3300000-0000-4000-8000-000000000008')$$,'23514',NULL,'Invalidated result blocks release');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.persist_hardness_result('f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020'))$$,'23514',NULL,'Cannot recompute from unapproved revision');
SELECT isnt_empty($$UPDATE public.results SET entered_value='50',canonical_value=50,draft_edit_reason='Synthetic calcium correction',draft_edit_number=draft_edit_number+1 WHERE id='f3300000-0000-4000-8000-000000000018' RETURNING id$$,'Correct calcium measurement');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f3300000-0000-4000-8000-000000000018' RETURNING id$$,'Resubmit calcium');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id='f3300000-0000-4000-8000-000000000018' RETURNING id$$,'Review correction');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id='f3300000-0000-4000-8000-000000000018' RETURNING id$$,'Approve corrected calcium');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.persist_calculation_for_actor('f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000001','f3300000-0000-4000-8000-000000000008','f3300000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f3300000-0000-4000-8000-000000000020')),174.266::numeric,'Session-bound calculation uses corrected independently approved input');
SELECT is((SELECT count(*) FROM public.result_calculation_provenance WHERE result_id='f3300000-0000-4000-8000-000000000020'),2::bigint,'Original and recomputed proofs retained');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f3300000-0000-4000-8000-000000000020' RETURNING id$$,'Submit recomputed hardness');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id='f3300000-0000-4000-8000-000000000020' RETURNING id$$,'Review recomputed hardness');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id='f3300000-0000-4000-8000-000000000020' RETURNING id$$,'Approve recomputed hardness');
SELECT is((SELECT status FROM public.samples WHERE id='f3300000-0000-4000-8000-000000000009'),'completed'::public.sample_status,'Independent reapproval restores completed status');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
-- Simulate an old approval under a reserved calculation code before release.
-- The current measured catalogue method stays unchanged.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
CREATE TEMP TABLE legacy_release_method_fixture ON COMMIT DROP AS
 SELECT result_id,approved_at,metadata FROM public.result_approval_snapshots
 WHERE result_id='f3300000-0000-4000-8000-000000000022';
UPDATE public.result_approval_snapshots SET metadata=jsonb_set(metadata,'{method_code}','"CALC_LSI"'::jsonb)
 WHERE result_id='f3300000-0000-4000-8000-000000000022';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.release_project('f3300000-0000-4000-8000-000000000008')$q$,'23514',NULL,'Historical reserved approval blocks release before project is locked');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.result_approval_snapshots a SET metadata=t.metadata FROM legacy_release_method_fixture t
 WHERE a.result_id=t.result_id AND a.approved_at=t.approved_at;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.release_project('f3300000-0000-4000-8000-000000000008','Synthetic authorized release for browser retrieval')$q$,'Release only after all results approved');
SELECT ok((SELECT canonical_value=150 AND status='approved' AND is_calculated IS FALSE FROM public.results WHERE id='f3300000-0000-4000-8000-000000000022'),'Measured hardness remains distinct after corrected calculation and release');
SELECT ok((SELECT analytical_value->>'is_calculated'='false' AND (analytical_value->>'canonical_value')::numeric=150 FROM public.result_approval_snapshots WHERE result_id='f3300000-0000-4000-8000-000000000022'),'Measured hardness approval carries its own analytical value');
-- Certificate source must select only the final approval revision and preserve measured hardness.
RESET ROLE;
SELECT ok(NOT has_function_privilege('authenticated','public.store_first_certificate(uuid,uuid,boolean,text,text)','EXECUTE'),'Browser cannot supply certificate PDF');
SELECT ok(NOT has_table_privilege('authenticated','public.issued_certificates','UPDATE'),'Certificate cannot be overwritten by browser');
SET LOCAL ROLE service_role;
SELECT throws_ok($$SELECT public.certificate_source('f3300000-0000-4000-8000-000000000003','f3300000-0000-4000-8000-000000000008',true)$$,'42501',NULL,'Analyst cannot authorize certificate');
SELECT is((SELECT (a->'analytical_value'->>'canonical_value_text')::numeric FROM jsonb_array_elements(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->'results') a WHERE a->>'result_id'='f3300000-0000-4000-8000-000000000020'),174.266::numeric,'Certificate source uses final hardness approval, not invalidated 149.296');
SELECT is((SELECT (a->'analytical_value'->>'canonical_value_text')::numeric FROM jsonb_array_elements(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->'results') a WHERE a->>'result_id'='f3300000-0000-4000-8000-000000000022'),150::numeric,'Measured hardness distinct in certificate source');
SELECT is(jsonb_array_length(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false)::jsonb->'results'),3,'Explicit exclusion omits only calculated result');
SELECT is((public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->>'sample_count')::integer,1,'Four analytical results represent one sample');
SELECT ok((SELECT count(*)=4 AND bool_and(v->>'sample_record_id'='f3300000-0000-4000-8000-000000000009') FROM jsonb_array_elements(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->'results') v),'All four results carry the exact stable sample record ID');
SELECT is(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->>'sampler_name','Synthetic Sampler','Recorded sampler retained');
SELECT is(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->'results'->0->>'sampling_type','grab','Recorded sampling type retained');
SELECT is(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->'results'->0->'container_types','["Glass","Plastic"]'::jsonb,'Recorded containers retained');
SELECT is((public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->'results'->0->>'container_count')::integer,2,'Recorded container count retained');
SELECT is(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->>'report_metadata_version','2','New original uses condition-aware metadata version');
SELECT ok((SELECT bool_and(v->'sample_condition'='{"glass":"seal_broken","plastic":"intact"}'::jsonb AND v->>'preservation_type'='Ice (4 C)') FROM jsonb_array_elements(public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)::jsonb->'results') v),'All result blocks retain exact recorded condition and preservation');
SELECT throws_ok($$SELECT public.store_first_certificate('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true,'{}','AA==')$$,'PT409',NULL,'Stale/forged manifest refused');
SELECT throws_ok($$SELECT public.store_first_certificate('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true,public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true),'AA==')$$,'22023',NULL,'Invalid artifact refused');

-- A valid synthetic blank PDF fixture exercises binary persistence only; the
-- edge renderer has its own tests and is not claimed to have run in pgTAP.
SELECT is(public.store_first_certificate('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true,public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true),'JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDEKL0tpZHMgWyA0IDAgUiBdCj4+CmVuZG9iagozIDAgb2JqCjw8Ci9UeXBlIC9DYXRhbG9nCi9QYWdlcyAyIDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovVHlwZSAvUGFnZQovUmVzb3VyY2VzIDw8Cj4+Ci9NZWRpYUJveCBbIDAuMCAwLjAgNzIgNzIgXQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagp4cmVmCjAgNQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA1NCAwMDAwMCBuIAowMDAwMDAwMTEzIDAwMDAwIG4gCjAwMDAwMDAxNjIgMDAwMDAgbiAKdHJhaWxlcgo8PAovU2l6ZSA1Ci9Sb290IDMgMCBSCi9JbmZvIDEgMCBSCj4+CnN0YXJ0eHJlZgoyNTQKJSVFT0YK'),
 'COA-F3300000000040008000000000000008','First certificate is stored with stable number');
SELECT throws_ok($$SELECT public.store_first_certificate('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true,public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true),'JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDEKL0tpZHMgWyA0IDAgUiBdCj4+CmVuZG9iagozIDAgb2JqCjw8Ci9UeXBlIC9DYXRhbG9nCi9QYWdlcyAyIDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovVHlwZSAvUGFnZQovUmVzb3VyY2VzIDw8Cj4+Ci9NZWRpYUJveCBbIDAuMCAwLjAgNzIgNzIgXQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagp4cmVmCjAgNQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA1NCAwMDAwMCBuIAowMDAwMDAwMTEzIDAwMDAwIG4gCjAwMDAwMDAxNjIgMDAwMDAgbiAKdHJhaWxlcgo8PAovU2l6ZSA1Ci9Sb290IDMgMCBSCi9JbmZvIDEgMCBSCj4+CnN0YXJ0eHJlZgoyNTQKJSVFT0YK')$$,'23505',NULL,'Original cannot be replaced');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.get_issued_certificate('f3300000-0000-4000-8000-000000000008')$$,'42501',NULL,'Analyst cannot retrieve certificate');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT ok(decode(public.get_issued_certificate('f3300000-0000-4000-8000-000000000008')::jsonb->>'pdf_base64','base64')=decode('JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDEKL0tpZHMgWyA0IDAgUiBdCj4+CmVuZG9iagozIDAgb2JqCjw8Ci9UeXBlIC9DYXRhbG9nCi9QYWdlcyAyIDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovVHlwZSAvUGFnZQovUmVzb3VyY2VzIDw8Cj4+Ci9NZWRpYUJveCBbIDAuMCAwLjAgNzIgNzIgXQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagp4cmVmCjAgNQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA1NCAwMDAwMCBuIAowMDAwMDAwMTEzIDAwMDAwIG4gCjAwMDAwMDAxNjIgMDAwMDAgbiAKdHJhaWxlcgo8PAovU2l6ZSA1Ci9Sb290IDMgMCBSCi9JbmZvIDEgMCBSCj4+CnN0YXJ0eHJlZgoyNTQKJSVFT0YK','base64'),'Exact original PDF bytes retrieved');
SELECT is((public.get_issued_certificate('f3300000-0000-4000-8000-000000000008')::jsonb->>'release_date')::date,(SELECT results_issued_date FROM public.projects WHERE id='f3300000-0000-4000-8000-000000000008'),'Fixed recorded release date');
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
-- The assigned configuration must remain immutable. Model an independent revised
-- configuration for future work without disabling the production integrity trigger.
SELECT throws_ok($q$UPDATE public.parameter_configs SET mdl=0.2 WHERE id='f3300000-0000-4000-8000-000000000015'$q$,'23514','Assigned parameter configuration requires a controlled revision','Assigned configuration cannot be overwritten after issuance');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000032','HARD-M-V2','Synthetic revised measured method','EPA','f3300000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000033','f3300000-0000-4000-8000-000000000012','surface_water','f3300000-0000-4000-8000-000000000032','mg/L',0.2,0.5,1,'f3300000-0000-4000-8000-000000000001');
SELECT is((SELECT mdl FROM public.parameter_configs WHERE id='f3300000-0000-4000-8000-000000000033'),0.2::numeric,'New method configuration carries revised MDL without mutating historical assignment');
SELECT is((SELECT mdl FROM public.parameter_configs WHERE id='f3300000-0000-4000-8000-000000000015'),0.1::numeric,'Original assigned configuration remains unchanged');
SELECT is((SELECT (a->'metadata'->>'mdl')::numeric FROM public.issued_certificates c CROSS JOIN LATERAL jsonb_array_elements(c.manifest->'results') a WHERE c.project_id='f3300000-0000-4000-8000-000000000008' AND a->>'result_id'='f3300000-0000-4000-8000-000000000018'),0.1::numeric,'Stored certificate retains approval-time MDL');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT ok(decode(public.get_issued_certificate('f3300000-0000-4000-8000-000000000008')::jsonb->>'pdf_base64','base64')=decode('JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDEKL0tpZHMgWyA0IDAgUiBdCj4+CmVuZG9iagozIDAgb2JqCjw8Ci9UeXBlIC9DYXRhbG9nCi9QYWdlcyAyIDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovVHlwZSAvUGFnZQovUmVzb3VyY2VzIDw8Cj4+Ci9NZWRpYUJveCBbIDAuMCAwLjAgNzIgNzIgXQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagp4cmVmCjAgNQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA1NCAwMDAwMCBuIAowMDAwMDAwMTEzIDAwMDAwIG4gCjAwMDAwMDAxNjIgMDAwMDAgbiAKdHJhaWxlcgo8PAovU2l6ZSA1Ci9Sb290IDMgMCBSCi9JbmZvIDEgMCBSCj4+CnN0YXJ0eHJlZgoyNTQKJSVFT0YK','base64'),'Same original retrieved after config change');
RESET ROLE;

-- Archives contain the actual original and tenant boundaries still apply.
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT ok(decode(public.export_released_project_records('f3300000-0000-4000-8000-000000000008')::jsonb->'issued_certificate'->>'pdf_base64','base64')=decode('JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDEKL0tpZHMgWyA0IDAgUiBdCj4+CmVuZG9iagozIDAgb2JqCjw8Ci9UeXBlIC9DYXRhbG9nCi9QYWdlcyAyIDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovVHlwZSAvUGFnZQovUmVzb3VyY2VzIDw8Cj4+Ci9NZWRpYUJveCBbIDAuMCAwLjAgNzIgNzIgXQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagp4cmVmCjAgNQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA1NCAwMDAwMCBuIAowMDAwMDAwMTEzIDAwMDAwIG4gCjAwMDAwMDAxNjIgMDAwMDAgbiAKdHJhaWxlcgo8PAovU2l6ZSA1Ci9Sb290IDMgMCBSCi9JbmZvIDEgMCBSCj4+CnN0YXJ0eHJlZgoyNTQKJSVFT0YK','base64'),'Released archive contains exact original');
SELECT ok(decode(public.export_laboratory_records()::jsonb->'issued_certificates'->0->>'pdf_base64','base64')=decode('JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDEKL0tpZHMgWyA0IDAgUiBdCj4+CmVuZG9iagozIDAgb2JqCjw8Ci9UeXBlIC9DYXRhbG9nCi9QYWdlcyAyIDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovVHlwZSAvUGFnZQovUmVzb3VyY2VzIDw8Cj4+Ci9NZWRpYUJveCBbIDAuMCAwLjAgNzIgNzIgXQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagp4cmVmCjAgNQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA1NCAwMDAwMCBuIAowMDAwMDAwMTEzIDAwMDAwIG4gCjAwMDAwMDAxNjIgMDAwMDAgbiAKdHJhaWxlcgo8PAovU2l6ZSA1Ci9Sb290IDMgMCBSCi9JbmZvIDEgMCBSCj4+CnN0YXJ0eHJlZgoyNTQKJSVFT0YK','base64'),'Laboratory archive contains exact original');
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
INSERT INTO auth.users(id,email) VALUES ('f3300000-0000-4000-8000-000000000030','other-qa@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3300000-0000-4000-8000-000000000031','Other synthetic lab','other-hardness-synthetic-lab');
UPDATE public.profiles SET organization_id='f3300000-0000-4000-8000-000000000031',full_name='Other synthetic QA' WHERE id='f3300000-0000-4000-8000-000000000030';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f3300000-0000-4000-8000-000000000030','qa_officer','f3300000-0000-4000-8000-000000000031');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000030","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.get_issued_certificate('f3300000-0000-4000-8000-000000000008')$q$,'42501',NULL,'Other laboratory QA cannot retrieve original');
RESET ROLE;
SET LOCAL ROLE service_role;
SELECT throws_ok($q$SELECT public.certificate_source('f3300000-0000-4000-8000-000000000030','f3300000-0000-4000-8000-000000000008',true)$q$,'42501',NULL,'Other laboratory QA cannot authorize original');
RESET ROLE;

-- Scope-only amendments preserve the original; actual rendered artifacts are
-- tested by ci-local-certificate-edge.sh on the separate local stack.
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
SET LOCAL ROLE service_role;
SELECT throws_ok($q$SELECT public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true,1,'No change')$q$,'23514',NULL,'No-op scope amendment denied');
SELECT throws_ok($q$SELECT public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'')$q$,'22023',NULL,'Amendment reason required');
SELECT throws_ok($q$SELECT public.certificate_amendment_source('f3300000-0000-4000-8000-000000000002','f3300000-0000-4000-8000-000000000008',false,1,'Not QA')$q$,'42501',NULL,'Non-QA amendment refused');
SELECT throws_ok($q$SELECT public.certificate_amendment_source('f3300000-0000-4000-8000-000000000030','f3300000-0000-4000-8000-000000000008',false,1,'Other lab')$q$,'42501',NULL,'Cross-laboratory amendment refused');
SELECT throws_ok($q$SELECT public.store_certificate_amendment('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope','{}','JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDEKL0tpZHMgWyA0IDAgUiBdCj4+CmVuZG9iagozIDAgb2JqCjw8Ci9UeXBlIC9DYXRhbG9nCi9QYWdlcyAyIDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovVHlwZSAvUGFnZQovUmVzb3VyY2VzIDw8Cj4+Ci9NZWRpYUJveCBbIDAuMCAwLjAgNzIgNzIgXQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagp4cmVmCjAgNQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA1NCAwMDAwMCBuIAowMDAwMDAwMTEzIDAwMDAwIG4gCjAwMDAwMDAxNjIgMDAwMDAgbiAKdHJhaWxlcgo8PAovU2l6ZSA1Ci9Sb290IDMgMCBSCi9JbmZvIDEgMCBSCj4+CnN0YXJ0eHJlZgoyNTQKJSVFT0YK')$q$,'PT409',NULL,'Forged amendment manifest denied');
SELECT is((public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope')::jsonb->>'version')::integer,2,'Next certificate version generated');
SELECT is(public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope')::jsonb->>'original_certificate_number','COA-F3300000000040008000000000000008','Amendment references original number');
SELECT is(jsonb_array_length(public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope')::jsonb->'results'),3,'Scope-only amendment excludes derived result');
SELECT is(public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope')::jsonb->>'sampler_name','Synthetic Sampler','Amendment freezes original sampler');
SELECT is(public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope')::jsonb->'results'->0->'container_types','["Glass","Plastic"]'::jsonb,'Amendment retains sampled container evidence');
SELECT ok((SELECT bool_and(v->'sample_condition'='{"glass":"seal_broken","plastic":"intact"}'::jsonb AND v->>'preservation_type'='Ice (4 C)') FROM jsonb_array_elements(public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope')::jsonb->'results') v),'Amendment retains exact version-2 condition evidence');

SELECT is(public.store_certificate_amendment('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope',public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope'),'JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDEKL0tpZHMgWyA0IDAgUiBdCj4+CmVuZG9iagozIDAgb2JqCjw8Ci9UeXBlIC9DYXRhbG9nCi9QYWdlcyAyIDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovVHlwZSAvUGFnZQovUmVzb3VyY2VzIDw8Cj4+Ci9NZWRpYUJveCBbIDAuMCAwLjAgNzIgNzIgXQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagp4cmVmCjAgNQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA1NCAwMDAwMCBuIAowMDAwMDAwMTEzIDAwMDAwIG4gCjAwMDAwMDAxNjIgMDAwMDAgbiAKdHJhaWxlcgo8PAovU2l6ZSA1Ci9Sb290IDMgMCBSCi9JbmZvIDEgMCBSCj4+CnN0YXJ0eHJlZgoyNTQKJSVFT0YK'),'COA-F3300000000040008000000000000008','Amendment stored under original certificate number');
SELECT throws_ok($q$SELECT public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false,1,'Correct reporting scope')$q$,'PT409',NULL,'Stale amendment refused');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)$q$,'42501',NULL,'Analyst cannot retrieve amendment');
SELECT throws_ok($q$SELECT public.get_issued_certificate_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',2)$q$,'42501',NULL,'Bound retrieval preserves analyst denial');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000030","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)$q$,'42501',NULL,'Other QA cannot retrieve amendment');
SELECT throws_ok($q$SELECT public.get_issued_certificate_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',2)$q$,'42501',NULL,'Bound retrieval preserves cross-lab denial');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.certificate_amendment_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true,2,'Browser bypass')$q$,'42501',NULL,'Browser cannot access server amendment source');
SELECT throws_ok($q$SELECT public.store_certificate_amendment('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true,2,'Browser bypass','{}','AA==')$q$,'42501',NULL,'Browser cannot store its own PDF');
SELECT is((public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',NULL)::jsonb->>'version')::integer,2,'Latest retrieval selects amendment');
SELECT is(public.get_issued_certificate_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',2)::jsonb->>'pdf_base64',public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)::jsonb->>'pdf_base64','Bound retrieval preserves exact bytes');
SELECT is(public.get_issued_certificate_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',2)::jsonb->>'retrieved_by',auth.uid()::text,'Bound retrieval records intended actor');
SELECT is(public.get_issued_certificate_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',2)::jsonb->>'project_id','f3300000-0000-4000-8000-000000000008','Bound retrieval records project identity');
SELECT throws_ok($q$SELECT public.get_issued_certificate_for_actor('f3300000-0000-4000-8000-000000000003',public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',2)$q$,'42501',NULL,'Changed actor cannot reuse retrieval');
SELECT throws_ok($q$SELECT public.get_issued_certificate_for_actor(auth.uid(),'f3300000-0000-4000-8000-000000000999','f3300000-0000-4000-8000-000000000008',2)$q$,'42501',NULL,'Changed laboratory cannot reuse retrieval');
SELECT is((public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',1)::jsonb->>'version')::integer,1,'Original version retained');
SELECT is(public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',1)::jsonb->>'pdf_base64',public.get_issued_certificate('f3300000-0000-4000-8000-000000000008')::jsonb->>'pdf_base64','Original retrieval byte-identical');
SELECT ok(public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',3) IS NULL,'Nonexistent version not fabricated');
SELECT throws_ok($q$SELECT public.export_released_project_records('f3300000-0000-4000-8000-000000000008')$q$,'42501',NULL,'QA cannot bulk export amendment archive');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is(jsonb_array_length(public.export_released_project_records('f3300000-0000-4000-8000-000000000008')::jsonb->'certificate_amendments'),1,'Project archive includes amendment');
SELECT is(public.export_released_project_records('f3300000-0000-4000-8000-000000000008')::jsonb->'certificate_amendments'->0->>'pdf_base64',public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)::jsonb->>'pdf_base64','Project archive amendment bytes match retrieval');
SELECT is(public.export_laboratory_records()::jsonb->'certificate_amendments'->0->>'pdf_base64',public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)::jsonb->>'pdf_base64','Laboratory archive amendment bytes match retrieval');
SELECT is(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'certificate_amendments',NULL,100)::jsonb->'records'->0->'record'->>'pdf_base64',public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',2)::jsonb->>'pdf_base64','Paged archive exact amendment PDF');
SELECT is(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'issued_certificates',NULL,100)::jsonb->'records'->0->'record'->>'pdf_base64',public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',1)::jsonb->>'pdf_base64','Paged archive exact original PDF');
SELECT is(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'certificate_amendments',NULL,100)::jsonb->>'page_size','1','One certificate per page');
SELECT is(v->>'pdf_sha256',encode(sha256(decode(v->>'pdf_base64','base64')),'hex'),'Original complete project archive fingerprint')
FROM (SELECT public.export_released_project_records('f3300000-0000-4000-8000-000000000008')::jsonb->'issued_certificate' v) q;
SELECT is(v->>'pdf_sha256',encode(sha256(decode(v->>'pdf_base64','base64')),'hex'),'Amendment complete project archive fingerprint')
FROM (SELECT public.export_released_project_records('f3300000-0000-4000-8000-000000000008')::jsonb->'certificate_amendments'->0 v) q;
SELECT is(v->>'pdf_sha256',encode(sha256(decode(v->>'pdf_base64','base64')),'hex'),'Original complete laboratory archive fingerprint')
FROM (SELECT public.export_laboratory_records()::jsonb->'issued_certificates'->0 v) q;
SELECT is(v->>'pdf_sha256',encode(sha256(decode(v->>'pdf_base64','base64')),'hex'),'Amendment complete laboratory archive fingerprint')
FROM (SELECT public.export_laboratory_records()::jsonb->'certificate_amendments'->0 v) q;

-- Verify the authorized fingerprint against the exact stored bytes for both versions.
SELECT is(v->>'pdf_sha256',encode(sha256(decode(v->>'pdf_base64','base64')),'hex'),'Original retrieval fingerprint covers exact bytes')
FROM (SELECT public.get_issued_certificate_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',1)::jsonb v) q;
SELECT is(v->>'pdf_sha256',encode(sha256(decode(v->>'pdf_base64','base64')),'hex'),'Amended retrieval fingerprint covers exact bytes')
FROM (SELECT public.get_issued_certificate_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',2)::jsonb v) q;
SELECT is(v->>'pdf_sha256',encode(sha256(decode(v->>'pdf_base64','base64')),'hex'),'Original paged archive fingerprint covers exact bytes')
FROM (SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'issued_certificates',NULL,100)::jsonb->'records'->0->'record' v) q;
SELECT is(v->>'pdf_sha256',encode(sha256(decode(v->>'pdf_base64','base64')),'hex'),'Amended paged archive fingerprint covers exact bytes')
FROM (SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'certificate_amendments',NULL,100)::jsonb->'records'->0->'record' v) q;
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
-- Both retrieval entry points use the same departmental guard.
INSERT INTO public.departments(id,name,slug,organization_id) VALUES
 ('f3300000-0000-4000-8000-000000000032','Unassigned Department','unassigned-certificate-synthetic','f3300000-0000-4000-8000-000000000001');
UPDATE public.user_roles SET department_id='f3300000-0000-4000-8000-000000000032'
 WHERE user_id='f3300000-0000-4000-8000-000000000004' AND role='lab_supervisor';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.get_issued_certificate('f3300000-0000-4000-8000-000000000008')$q$,'42501',NULL,'Supervisor outside assigned department cannot use legacy retrieval');
SELECT throws_ok($q$SELECT public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',1)$q$,'42501',NULL,'Supervisor outside assigned department cannot use explicit version retrieval');
SELECT throws_ok($q$SELECT public.get_issued_certificate_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',1)$q$,'42501',NULL,'Bound retrieval preserves department guard');
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
-- Model a historical invalid approval snapshot using only this disposable fixture.
CREATE TEMP TABLE legacy_method_fixture ON COMMIT DROP AS
 SELECT result_id,approved_at,metadata FROM public.result_approval_snapshots
 WHERE result_id='f3300000-0000-4000-8000-000000000022';
UPDATE public.result_approval_snapshots SET metadata=jsonb_set(metadata,'{method_code}','"CALC_OH"'::jsonb)
 WHERE result_id='f3300000-0000-4000-8000-000000000022';
SET LOCAL ROLE service_role;
SELECT throws_ok($q$SELECT public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',true)$q$,'23514',NULL,'Historical manually entered hydroxide estimate blocks new certificate source');
SELECT throws_ok($q$SELECT public.certificate_source('f3300000-0000-4000-8000-000000000005','f3300000-0000-4000-8000-000000000008',false)$q$,'23514',NULL,'Excluding calculations cannot conceal a manually fabricated estimate');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT ok(public.get_issued_certificate_version('f3300000-0000-4000-8000-000000000008',1)::jsonb->>'pdf_base64'=public.get_issued_certificate('f3300000-0000-4000-8000-000000000008')::jsonb->>'pdf_base64','Historical issued artifact remains independently retrievable');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.result_approval_snapshots a SET metadata=t.metadata FROM legacy_method_fixture t
 WHERE a.result_id=t.result_id AND a.approved_at=t.approved_at;
-- #33/#35: current evidence must be scoped by actor, lab, project and result,
-- and use the retained calculation inputs rather than current catalogue values.
INSERT INTO public.validation_errors(result_id,organization_id,error_code,message,severity)
 VALUES ('f3300000-0000-4000-8000-000000000020','f3300000-0000-4000-8000-000000000001','REVIEW-SYN','Synthetic review warning','warning');
SELECT ok(NOT has_function_privilege('anon','public.review_result_evidence_for_actor(uuid,uuid,uuid,uuid[])','EXECUTE'),'Anonymous review evidence denied');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is((SELECT analyst_name FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])),'Synthetic Analyst','QA-only can see recorded analyst name without supervisor profile privileges');
SELECT is((SELECT flag_count FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])),1,'QA sees exact result flag count');
SELECT is((SELECT flags->0->>'message' FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])),'Synthetic review warning','QA receives the recorded flag');
SELECT is((SELECT (proof->>'output_value')::numeric FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])),174.266::numeric,'Current corrected proof only');
SELECT ok(EXISTS(SELECT 1 FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[]) e CROSS JOIN LATERAL jsonb_array_elements(e.proof->'inputs') i WHERE i->>'result_id'='f3300000-0000-4000-8000-000000000018' AND (i->>'value')::numeric=50),'Corrected approved calcium evidence retained');
SELECT ok((SELECT proof IS NULL FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000022']::uuid[])),'Measured hardness has no calculation proof');
SELECT is((SELECT count(*) FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000099']::uuid[])),0::bigint,'Nonexistent result returns no evidence');
SELECT throws_ok($q$SELECT * FROM public.review_result_evidence_for_actor('f3300000-0000-4000-8000-000000000003',public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])$q$,'42501',NULL,'Stale review actor denied');
SELECT throws_ok($q$SELECT * FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020','f3300000-0000-4000-8000-000000000020']::uuid[])$q$,'22023',NULL,'Duplicate result selection denied');
SELECT throws_ok($q$SELECT * FROM public.review_result_evidence_for_actor(auth.uid(),'f3300000-0000-4000-8000-000000000099','f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])$q$,'42501',NULL,'Wrong expected laboratory denied');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.user_roles SET department_id='f3300000-0000-4000-8000-000000000006'
 WHERE user_id='f3300000-0000-4000-8000-000000000004' AND role='lab_supervisor';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is((SELECT (proof->>'output_value')::numeric FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])),174.266::numeric,'Assigned supervisor-only receives exact current calculation proof');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.user_roles SET department_id='f3300000-0000-4000-8000-000000000032'
 WHERE user_id='f3300000-0000-4000-8000-000000000004' AND role='lab_supervisor';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT ok((SELECT proof IS NULL FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])),'Unassigned supervisor cannot acquire calculation proof through evidence RPC');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT * FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])$q$,'42501',NULL,'Analyst cannot invoke review evidence projection');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3300000-0000-4000-8000-000000000030","role":"authenticated"}';
SELECT throws_ok($q$SELECT * FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f3300000-0000-4000-8000-000000000008',ARRAY['f3300000-0000-4000-8000-000000000020']::uuid[])$q$,'42501',NULL,'Foreign QA cannot obtain project evidence');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT * FROM finish();
ROLLBACK;
