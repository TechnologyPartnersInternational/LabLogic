BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES ('f6000000-0000-4000-8000-000000000002','admin@workflow.test'),('f6000000-0000-4000-8000-000000000003','analyst@workflow.test'),('f6000000-0000-4000-8000-000000000004','supervisor@workflow.test'),('f6000000-0000-4000-8000-000000000005','qa@workflow.test'),('f6000000-0000-4000-8000-000000000006','other@workflow.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6000000-0000-4000-8000-000000000001','Workflow Lab','workflow-lab');
UPDATE public.profiles SET organization_id='f6000000-0000-4000-8000-000000000001' WHERE id IN ('f6000000-0000-4000-8000-000000000002','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000004','f6000000-0000-4000-8000-000000000005','f6000000-0000-4000-8000-000000000006');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f6000000-0000-4000-8000-000000000007','Custom A','custom-a','f6000000-0000-4000-8000-000000000001'),('f6000000-0000-4000-8000-000000000008','Custom B','custom-b','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f6000000-0000-4000-8000-000000000002','admin',NULL,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000003','wet_chemistry_analyst','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000003','lab_supervisor','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000004','lab_supervisor','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000004','qa_officer',NULL,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000005','qa_officer',NULL,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000006','wet_chemistry_analyst','f6000000-0000-4000-8000-000000000008','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f6000000-0000-4000-8000-000000000009','Client','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000010','WF-1','Workflow','f6000000-0000-4000-8000-000000000009','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000010','WF-S1','water',current_date,'f6000000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f6000000-0000-4000-8000-000000000012','WF-M','Method','EPA','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000013','Workflow parameter','WF-P','wet_chemistry','Physico-Chemical','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES ('f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000013','water','f6000000-0000-4000-8000-000000000012','mg/L',0.1,0.5,'f6000000-0000-4000-8000-000000000001');
UPDATE public.profiles SET full_name='Synthetic QA Approver' WHERE id='f6000000-0000-4000-8000-000000000005';
-- #8: second lab administrator and an unrelated department supervisor.
INSERT INTO auth.users(id,email) VALUES ('f6000000-0000-4000-8000-000000000022','external@workflow.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6000000-0000-4000-8000-000000000021','External Lab','workflow-external');
UPDATE public.profiles SET organization_id='f6000000-0000-4000-8000-000000000021' WHERE id='f6000000-0000-4000-8000-000000000022';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f6000000-0000-4000-8000-000000000022','admin','f6000000-0000-4000-8000-000000000021');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000006','lab_supervisor','f6000000-0000-4000-8000-000000000008','f6000000-0000-4000-8000-000000000001');

-- Separate identities: remove the fixture's combined role grants for this test.
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000003' AND role='lab_supervisor';
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000004' AND role='qa_officer';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit)
 VALUES('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','1.2',1.2,'mg/L','mg/L');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')))),1,'Submit selected version through browser RPC');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review','reject',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')) || jsonb_build_object('reason','Supervisor: check transcription'))),1,'reject selected version through browser RPC');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')) || jsonb_build_object('patch',jsonb_build_object('entered_value','1.3','canonical_value',1.3,'entered_unit','mg/L','canonical_unit','mg/L','draft_edit_reason','Synthetic correction after first return','analyst_notes','First response')))),1,'Save first response through browser RPC');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')))),1,'Submit selected version through browser RPC');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review','approve',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')))),1,'approve selected version through browser RPC');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed','reject',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')) || jsonb_build_object('reason','QA: confirm repeat'))),1,'reject selected version through browser RPC');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')) || jsonb_build_object('patch',jsonb_build_object('entered_value','1.4','canonical_value',1.4,'entered_unit','mg/L','canonical_unit','mg/L','draft_edit_reason','Synthetic correction after second return','analyst_notes','Second response')))),1,'Save second response through browser RPC');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')))),1,'Submit selected version through browser RPC');
CREATE TEMP VIEW feedback_events AS SELECT * FROM public.result_feedback_history_for_actor(auth.uid(),public.get_my_org_id(),
 'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',
 (SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'));
SELECT is((SELECT count(*) FROM feedback_events),6::bigint,'Analyst-only sees two returns, two saved notes, two resubmissions');
SELECT ok(EXISTS(SELECT 1 FROM feedback_events WHERE event_kind='rejected' AND reason='Supervisor: check transcription' AND actor_id='f6000000-0000-4000-8000-000000000004'),'Original supervisor reason and actor retained');
SELECT ok(EXISTS(SELECT 1 FROM feedback_events WHERE event_kind='note_saved' AND analyst_note='First response' AND actor_id='f6000000-0000-4000-8000-000000000003'),'Original note survives the later reply');
SELECT ok(EXISTS(SELECT 1 FROM feedback_events WHERE event_kind='rejected' AND reason='QA: confirm repeat' AND actor_id='f6000000-0000-4000-8000-000000000005'),'QA reason retained separately');
SELECT ok(EXISTS(SELECT 1 FROM feedback_events WHERE event_kind='resubmitted' AND analyst_note='Second response'),'Second response present at resubmission');
SELECT throws_ok($q$SELECT * FROM public.result_feedback_history_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015','2000-01-01T00:00:00Z')$q$,'PT409',NULL,'Stale result revision refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is((SELECT count(*) FROM feedback_events),6::bigint,'Assigned supervisor-only sees same history');
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review','approve',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')))),1,'approve selected version through browser RPC');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is((SELECT count(*) FROM feedback_events),6::bigint,'QA-only sees both rejection cycles');
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed','approve',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')))),1,'approve selected version through browser RPC');
SELECT is((SELECT count(*) FROM feedback_events),6::bigint,'Approval does not erase feedback history');
SELECT throws_ok($q$SELECT * FROM public.result_feedback_history_for_actor('f6000000-0000-4000-8000-000000000004',public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',now())$q$,'42501',NULL,'Stale actor denied');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT throws_ok($q$SELECT * FROM public.result_feedback_history_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',now())$q$,'42501',NULL,'Unassigned supervisor denied');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT throws_ok($q$SELECT * FROM public.result_feedback_history_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',now())$q$,'42501',NULL,'Cross-laboratory admin denied');
SELECT ok(NOT has_function_privilege('anon','public.result_feedback_history_for_actor(uuid,uuid,uuid,uuid,timestamptz,timestamptz,uuid)','EXECUTE'),'Anonymous feedback denied');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
