BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES ('f6400000-0000-4000-8000-000000000002','scope-correction-admin@synthetic.test'),('f6400000-0000-4000-8000-000000000003','scope-correction-analyst@synthetic.test'),('f6400000-0000-4000-8000-000000000004','scope-correction-supervisor@synthetic.test'),('f6400000-0000-4000-8000-000000000005','scope-correction-qa@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6400000-0000-4000-8000-000000000001','Hardness synthetic lab','scope-correction-synthetic-lab');
UPDATE public.profiles SET organization_id='f6400000-0000-4000-8000-000000000001',full_name=CASE id
 WHEN 'f6400000-0000-4000-8000-000000000002' THEN 'Synthetic Release Officer'
 WHEN 'f6400000-0000-4000-8000-000000000003' THEN 'Synthetic Analyst'
 WHEN 'f6400000-0000-4000-8000-000000000004' THEN 'Synthetic Supervisor'
 WHEN 'f6400000-0000-4000-8000-000000000005' THEN 'Synthetic Approving QA'
 END WHERE id IN ('f6400000-0000-4000-8000-000000000002','f6400000-0000-4000-8000-000000000003','f6400000-0000-4000-8000-000000000004','f6400000-0000-4000-8000-000000000005');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f6400000-0000-4000-8000-000000000006','Hardness','hardness-synthetic','f6400000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f6400000-0000-4000-8000-000000000002','admin',NULL,'f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000003','wet_chemistry_analyst','f6400000-0000-4000-8000-000000000006','f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000004','lab_supervisor','f6400000-0000-4000-8000-000000000006','f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000005','qa_officer',NULL,'f6400000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f6400000-0000-4000-8000-000000000007','Synthetic client','f6400000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id,sampler_name,sampler_company) VALUES ('f6400000-0000-4000-8000-000000000008','HARD-01','Synthetic hardness','f6400000-0000-4000-8000-000000000007','f6400000-0000-4000-8000-000000000001','Synthetic Sampler','Synthetic Sampling Co');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id,sample_type,collection_time,container_type,container_count,sample_condition,preservation_type) VALUES ('f6400000-0000-4000-8000-000000000009','f6400000-0000-4000-8000-000000000008','HARD-S1','surface_water',current_date,'f6400000-0000-4000-8000-000000000001','grab','09:15:00',ARRAY['Glass','Plastic'],2,'{"glass":"seal_broken","plastic":"intact"}'::jsonb,'Ice (4 C)');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f6400000-0000-4000-8000-000000000010','HARD-M','Synthetic measured method','EPA','f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000011','CALC_TH','Fixed hardness calculation','Laboratory','f6400000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f6400000-0000-4000-8000-000000000012','Calcium','Ca','wet_chemistry','Physico-Chemical','f6400000-0000-4000-8000-000000000006','f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000013','Magnesium','Mg','wet_chemistry','Physico-Chemical','f6400000-0000-4000-8000-000000000006','f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000014','Total Hardness','TH','wet_chemistry','Physico-Chemical','f6400000-0000-4000-8000-000000000006','f6400000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f6400000-0000-4000-8000-000000000015','f6400000-0000-4000-8000-000000000012','surface_water','f6400000-0000-4000-8000-000000000010','mg/L',0.1,0.5,1,'f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000016','f6400000-0000-4000-8000-000000000013','surface_water','f6400000-0000-4000-8000-000000000010','mg/L',0.1,0.5,1,'f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000017','f6400000-0000-4000-8000-000000000014','surface_water','f6400000-0000-4000-8000-000000000011','mg/L as CaCO3',0,0,1,'f6400000-0000-4000-8000-000000000001');
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides) VALUES ('f6400000-0000-4000-8000-000000000001','CALC_TH','Total Hardness','water_quality',true,'{"persist_authorized":1}'::jsonb);
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f6400000-0000-4000-8000-000000000018','f6400000-0000-4000-8000-000000000009','f6400000-0000-4000-8000-000000000015','f6400000-0000-4000-8000-000000000003','f6400000-0000-4000-8000-000000000001','draft','40',40,'mg/L','mg/L',false),
 ('f6400000-0000-4000-8000-000000000019','f6400000-0000-4000-8000-000000000009','f6400000-0000-4000-8000-000000000016','f6400000-0000-4000-8000-000000000003','f6400000-0000-4000-8000-000000000001','draft','12',12,'mg/L','mg/L',false),
 ('f6400000-0000-4000-8000-000000000020','f6400000-0000-4000-8000-000000000009','f6400000-0000-4000-8000-000000000017','f6400000-0000-4000-8000-000000000002','f6400000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
-- Independently measured hardness uses the same parameter but a separate method/configuration.
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f6400000-0000-4000-8000-000000000021','f6400000-0000-4000-8000-000000000014','surface_water','f6400000-0000-4000-8000-000000000010','mg/L as CaCO3',0,0,1,'f6400000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f6400000-0000-4000-8000-000000000022','f6400000-0000-4000-8000-000000000009','f6400000-0000-4000-8000-000000000021','f6400000-0000-4000-8000-000000000003','f6400000-0000-4000-8000-000000000001','draft','150',150,'mg/L as CaCO3','mg/L as CaCO3',false);
-- A separate measured-only sample; the previous owner later has both authorization roles.
INSERT INTO auth.users(id,email) VALUES ('f6400000-0000-4000-8000-000000000040','scope-correction-former@synthetic.test');
UPDATE public.profiles SET organization_id='f6400000-0000-4000-8000-000000000001',full_name='Former analytical owner' WHERE id='f6400000-0000-4000-8000-000000000040';
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f6400000-0000-4000-8000-000000000040','lab_supervisor','f6400000-0000-4000-8000-000000000006','f6400000-0000-4000-8000-000000000001'),('f6400000-0000-4000-8000-000000000040','qa_officer',NULL,'f6400000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES
 ('f6400000-0000-4000-8000-000000000041','f6400000-0000-4000-8000-000000000008','INDEPENDENT-MEASURED','surface_water',current_date,'f6400000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl,draft_handover_history)
 VALUES ('f6400000-0000-4000-8000-000000000042','f6400000-0000-4000-8000-000000000041','f6400000-0000-4000-8000-000000000015','f6400000-0000-4000-8000-000000000003','f6400000-0000-4000-8000-000000000001','draft','5',5,'mg/L','mg/L',false,
 jsonb_build_array(jsonb_build_object('from_actor','f6400000-0000-4000-8000-000000000040','to_actor','f6400000-0000-4000-8000-000000000003','authorized_by','f6400000-0000-4000-8000-000000000002','reason','Synthetic historical handover','at',now())));
SELECT ok(NOT has_function_privilege('anon','public.persist_hardness_result(uuid,uuid,timestamptz)','EXECUTE'),'Anonymous calculation denied');
SELECT ok(NOT has_function_privilege('anon','public.persist_calculation_for_actor(uuid,uuid,uuid,uuid,timestamptz)','EXECUTE'),'Anonymous session-bound calculation denied');
SELECT ok(NOT has_function_privilege('anon','public.reopen_approval_for_actor(uuid,uuid,uuid,uuid,timestamptz,timestamptz,text)','EXECUTE'),'Anonymous session-bound correction denied');
SELECT ok(NOT has_table_privilege('authenticated','public.result_calculation_provenance','INSERT'),'Client cannot forge calculation proof');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.persist_hardness_result('f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f6400000-0000-4000-8000-000000000020'))$$,'23514',NULL,'Unapproved measured input withheld');
SELECT throws_ok($$UPDATE public.results SET entered_value='999',canonical_value=999,entered_by='f6400000-0000-4000-8000-000000000003' WHERE id='f6400000-0000-4000-8000-000000000020'$$,'42501',NULL,'Reserved calculation method cannot be manually filled');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id IN ('f6400000-0000-4000-8000-000000000018','f6400000-0000-4000-8000-000000000019','f6400000-0000-4000-8000-000000000022','f6400000-0000-4000-8000-000000000042') RETURNING id$$,'Measured inputs submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id IN ('f6400000-0000-4000-8000-000000000018','f6400000-0000-4000-8000-000000000019','f6400000-0000-4000-8000-000000000022','f6400000-0000-4000-8000-000000000042') RETURNING id$$,'Measured inputs reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id IN ('f6400000-0000-4000-8000-000000000018','f6400000-0000-4000-8000-000000000019','f6400000-0000-4000-8000-000000000022','f6400000-0000-4000-8000-000000000042') RETURNING id$$,'Measured inputs approved');
SELECT throws_ok($$SELECT public.persist_hardness_result('f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f6400000-0000-4000-8000-000000000020'))$$,'42501',NULL,'QA cannot enter calculated result as analyst');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000001','f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f6400000-0000-4000-8000-000000000020'))$q$,'42501',NULL,'Stale calculation actor denied before write');
SELECT throws_ok($q$SELECT public.persist_calculation_for_actor('f6400000-0000-4000-8000-000000000003','f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f6400000-0000-4000-8000-000000000020'))$q$,'42501',NULL,'Stale calculation laboratory denied before write');
SELECT is(public.persist_calculation_for_actor('f6400000-0000-4000-8000-000000000003','f6400000-0000-4000-8000-000000000001','f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000020',(SELECT updated_at FROM public.results WHERE id='f6400000-0000-4000-8000-000000000020')),149.296::numeric,'Session-bound server persists fixed-factor total hardness');
SELECT is((SELECT canonical_value FROM public.results WHERE id='f6400000-0000-4000-8000-000000000020'),149.296::numeric,'Authoritative value in ordinary results row');
SELECT ok((SELECT is_calculated AND calculation_provenance_id IS NOT NULL FROM public.results WHERE id='f6400000-0000-4000-8000-000000000020'),'Calculation identity and proof stored');
SELECT is((SELECT jsonb_array_length(input_snapshots) FROM public.result_calculation_provenance WHERE result_id='f6400000-0000-4000-8000-000000000020'),2,'Both measured approval events preserved');
SELECT throws_ok($$UPDATE public.results SET entered_value='1',canonical_value=1 WHERE id='f6400000-0000-4000-8000-000000000020'$$,'42501',NULL,'Direct client cannot edit calculated value');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f6400000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result submitted through normal review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id='f6400000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result reviewed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id='f6400000-0000-4000-8000-000000000020' RETURNING id$$,'Calculated result independently approved');
SELECT is((SELECT status FROM public.samples WHERE id='f6400000-0000-4000-8000-000000000009'),'completed'::public.sample_status,'Calculated and measured independent approvals complete sample');
SELECT ok((SELECT (analytical_value->>'is_calculated')::boolean AND analytical_value->>'calculation_provenance_id' IS NOT NULL FROM public.result_approval_snapshots WHERE result_id='f6400000-0000-4000-8000-000000000020'),'Approval snapshot identifies derived result and proof');

SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.release_project('f6400000-0000-4000-8000-000000000008')$q$,'Release mixed calculated and independently measured project');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';

SELECT lives_ok($q$SELECT public.store_first_certificate('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',true,public.certificate_source('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',true),encode(convert_to('%PDF-1.4 scope correction original','UTF8'),'base64'))$q$,'Store actual original mixed-scope manifest');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is(public.request_analytical_amendment_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000043',1,encode(pg_catalog.sha256(convert_to('%PDF-1.4 scope correction original','UTF8')),'hex'),ARRAY['f6400000-0000-4000-8000-000000000042'::uuid],'Correct independent measurement'),'f6400000-0000-4000-8000-000000000043'::uuid,'Request correction only for unrelated measured sample');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.record_analytical_amendment_candidate_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000006','f6400000-0000-4000-8000-000000000043','f6400000-0000-4000-8000-000000000042',1,encode(pg_catalog.sha256(convert_to('%PDF-1.4 scope correction original','UTF8')),'hex'),0,'6','Correct measured value'),1,'Create immutable measured correction');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
CREATE TEMP TABLE scope_correction_token AS SELECT public.analytical_amendment_review_state('f6400000-0000-4000-8000-000000000043','f6400000-0000-4000-8000-000000000042',1)->>'token' AS token;
GRANT SELECT ON scope_correction_token TO authenticated;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.transition_analytical_amendment_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000043','f6400000-0000-4000-8000-000000000042',1,0,(SELECT token FROM scope_correction_token),'submitted','Bench checked'),1,'Analyst submits correction');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000040","role":"authenticated"}';
SELECT is(public.get_analytical_amendment_review_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008')->'rows'->0->>'can_review','false','Former owner cannot review in register');
SELECT throws_ok($q$SELECT public.transition_analytical_amendment_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000043','f6400000-0000-4000-8000-000000000042',1,1,(SELECT token FROM scope_correction_token),'reviewed','Former owner')$q$,'42501',NULL,'Former owner denied supervisory review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_analytical_amendment_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000043','f6400000-0000-4000-8000-000000000042',1,1,(SELECT token FROM scope_correction_token),'reviewed','Independent review'),2,'Independent supervisor reviews');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000040","role":"authenticated"}';
SELECT is(public.get_analytical_amendment_review_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008')->'rows'->0->>'can_qa','false','Former owner cannot approve in register');
SELECT throws_ok($q$SELECT public.transition_analytical_amendment_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000043','f6400000-0000-4000-8000-000000000042',1,2,(SELECT token FROM scope_correction_token),'approved','Former owner')$q$,'42501',NULL,'Former owner denied QA approval');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6400000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is(public.transition_analytical_amendment_for_actor(auth.uid(),public.get_my_org_id(),'f6400000-0000-4000-8000-000000000008','f6400000-0000-4000-8000-000000000043','f6400000-0000-4000-8000-000000000042',1,2,(SELECT token FROM scope_correction_token),'approved','Independent approval'),3,'Independent QA approves');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT throws_ok($q$SELECT public.analytical_certificate_amendment_source('f6400000-0000-4000-8000-000000000040','f6400000-0000-4000-8000-000000000008',true,'f6400000-0000-4000-8000-000000000043',1,encode(pg_catalog.sha256(convert_to('%PDF-1.4 scope correction original','UTF8')),'hex'),'Former owner attempts issue')$q$,'42501',NULL,'Former owner cannot issue correction');
SELECT lives_ok($q$SELECT public.store_analytical_certificate_amendment('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',true,'f6400000-0000-4000-8000-000000000043',1,encode(pg_catalog.sha256(convert_to('%PDF-1.4 scope correction original','UTF8')),'hex'),'Correct unrelated measurement',public.analytical_certificate_amendment_source('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',true,'f6400000-0000-4000-8000-000000000043',1,encode(pg_catalog.sha256(convert_to('%PDF-1.4 scope correction original','UTF8')),'hex'),'Correct unrelated measurement'),encode(convert_to('%PDF-1.4 scope correction version two','UTF8'),'base64'))$q$,'Issue independently approved correction on mixed project');
SELECT is((SELECT v FROM jsonb_array_elements((public.certificate_amendment_source('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',false,2,'Change reporting scope'))::jsonb->'results') v WHERE v->>'result_id'='f6400000-0000-4000-8000-000000000042')->'analytical_value'->>'entered_value','6','Scope exclusion preserves corrected measured value');
SELECT ok((SELECT v FROM jsonb_array_elements((public.certificate_amendment_source('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',false,2,'Change reporting scope'))::jsonb->'results') v WHERE v->>'result_id'='f6400000-0000-4000-8000-000000000020') IS NULL,'Scope exclusion omits calculated result only');
SELECT lives_ok($q$SELECT public.store_certificate_amendment('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',false,2,'Change reporting scope',public.certificate_amendment_source('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',false,2,'Change reporting scope'),encode(convert_to('%PDF-1.4 scope correction version three','UTF8'),'base64'))$q$,'Issue measured-only scope after analytical correction');
SELECT is((SELECT v FROM jsonb_array_elements((public.certificate_amendment_source('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',true,3,'Change reporting scope'))::jsonb->'results') v WHERE v->>'result_id'='f6400000-0000-4000-8000-000000000042')->'analytical_value'->>'entered_value','6','Reinclude scope without resurrecting old measurement');
SELECT is((SELECT v FROM jsonb_array_elements((public.certificate_amendment_source('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',true,3,'Change reporting scope'))::jsonb->'results') v WHERE v->>'result_id'='f6400000-0000-4000-8000-000000000020')->'analytical_value'->'canonical_value','149.296'::jsonb,'Reinclude exact independently approved calculated value');
SELECT lives_ok($q$SELECT public.store_certificate_amendment('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',true,3,'Change reporting scope',public.certificate_amendment_source('f6400000-0000-4000-8000-000000000005','f6400000-0000-4000-8000-000000000008',true,3,'Change reporting scope'),encode(convert_to('%PDF-1.4 scope correction version four','UTF8'),'base64'))$q$,'Issue re-included calculated scope after correction');
SELECT is((SELECT r.entered_value FROM public.results r WHERE r.id='f6400000-0000-4000-8000-000000000042'),'5','Original released result remains immutable');
SELECT is((SELECT encode(pg_catalog.sha256(i.pdf_bytes),'hex') FROM public.issued_certificates i WHERE i.project_id='f6400000-0000-4000-8000-000000000008'),encode(pg_catalog.sha256(convert_to('%PDF-1.4 scope correction original','UTF8')),'hex'),'Original artifact remains byte-identical');
SELECT ok(NOT has_function_privilege('authenticated','public.certificate_scope_replay_rows(uuid,uuid,jsonb)','EXECUTE'),'Browser cannot replay arbitrary scope evidence');
SELECT * FROM finish();
ROLLBACK;
