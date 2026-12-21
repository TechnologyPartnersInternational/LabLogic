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
UPDATE public.profiles SET full_name='Synthetic Release Officer' WHERE id='f6000000-0000-4000-8000-000000000002';
UPDATE public.profiles SET full_name='Synthetic QA Approver' WHERE id='f6000000-0000-4000-8000-000000000005';
-- #8: second lab administrator and an unrelated department supervisor.
INSERT INTO auth.users(id,email) VALUES ('f6000000-0000-4000-8000-000000000022','external@workflow.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6000000-0000-4000-8000-000000000021','External Lab','workflow-external');
UPDATE public.profiles SET organization_id='f6000000-0000-4000-8000-000000000021' WHERE id='f6000000-0000-4000-8000-000000000022';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f6000000-0000-4000-8000-000000000022','admin','f6000000-0000-4000-8000-000000000021');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000006','lab_supervisor','f6000000-0000-4000-8000-000000000008','f6000000-0000-4000-8000-000000000001');

-- #35: these hot authorization predicates may reuse query plans, never a
-- previous actor's identity or role decision. Exercise the same backend
-- across actor changes, foreign and unassigned accounts, and suspended staff.
INSERT INTO auth.users(id,email) VALUES
 ('f6000000-0000-4000-8000-000000000030','unconfigured-plan@workflow.test'),
 ('f6000000-0000-4000-8000-000000000031','suspended-plan@workflow.test');
UPDATE public.profiles SET organization_id='f6000000-0000-4000-8000-000000000001'
 WHERE id='f6000000-0000-4000-8000-000000000031';
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f6000000-0000-4000-8000-000000000031','lab_supervisor','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001');
UPDATE public.profiles SET deactivated_at=now(),deactivated_by='f6000000-0000-4000-8000-000000000002'
 WHERE id='f6000000-0000-4000-8000-000000000031';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.get_my_org_id(),'f6000000-0000-4000-8000-000000000001'::uuid,'Active supervisor resolves own laboratory');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),true,'Assigned supervisor is authorized');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),false,'Supervisor does not inherit analyst authority');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Other department cannot inherit previous actor authority');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT is(public.get_my_org_id(),'f6000000-0000-4000-8000-000000000021'::uuid,'Foreign actor resolves own, not previous laboratory');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Foreign actor cannot inherit department authority');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000030","role":"authenticated"}';
SELECT is(public.get_my_org_id(),NULL::uuid,'Unconfigured actor has no laboratory');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Unconfigured actor has no department authority');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000031","role":"authenticated"}';
SELECT is(public.get_my_org_id(),NULL::uuid,'Suspended actor loses laboratory access');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Suspended supervisor with a retained role is denied');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),true,'Assigned analyst still authorized after identity switches');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';

-- Independent new fixture: two samples, one waiting result and one editable
-- result. Check the exact snapshot under separated roles.
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f6000000-0000-4000-8000-000000000024','f6000000-0000-4000-8000-000000000010','WF-S2','water',current_date,'f6000000-0000-4000-8000-000000000001');
CREATE FUNCTION pg_temp.review_snapshot() RETURNS jsonb LANGUAGE sql VOLATILE AS $snap$
 SELECT jsonb_build_object(
  'samples',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'status',s.status,'matrix',s.matrix))
      FROM public.samples s WHERE s.project_id='f6000000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'sample_id',r.sample_id,'updated_at',r.updated_at,
      'status',r.status,'entered_value',r.entered_value,'entered_by',r.entered_by,'reviewed_by',r.reviewed_by,'parameter_config_id',r.parameter_config_id))
      FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f6000000-0000-4000-8000-000000000010'),'[]'::jsonb),
  'evidence',coalesce((SELECT jsonb_agg(to_jsonb(e)) FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010',ARRAY['f6000000-0000-4000-8000-000000000015'::uuid]) e),'[]'::jsonb))
$snap$;
CREATE FUNCTION pg_temp.selected_review_item() RETURNS jsonb LANGUAGE sql VOLATILE AS $item$
 SELECT jsonb_build_array(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at))
 FROM public.results r WHERE r.id='f6000000-0000-4000-8000-000000000015'
$item$;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id) VALUES
 ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',auth.uid(),public.get_my_org_id()),
 ('f6000000-0000-4000-8000-000000000025','f6000000-0000-4000-8000-000000000024','f6000000-0000-4000-8000-000000000014',auth.uid(),public.get_my_org_id());
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
UPDATE public.results SET entered_value='1.2',canonical_value=1.2,entered_by=auth.uid() WHERE id IN ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000025');
UPDATE public.results SET status='pending_review' WHERE id='f6000000-0000-4000-8000-000000000015';
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT set_config('lablogic.test_review_snapshot',pg_temp.review_snapshot()::text,true);
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
UPDATE public.results SET entered_value='2.4',canonical_value=2.4,draft_edit_reason='Synthetic concurrent correction',draft_edit_number=draft_edit_number+1 WHERE id='f6000000-0000-4000-8000-000000000025';
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),current_setting('lablogic.test_review_snapshot')::jsonb)$$,'PT409',NULL,'Unselected result changed after confirmation; no approval');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'pending_review','Selected result remains unchanged');
SELECT throws_ok($$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),jsonb_set(pg_temp.review_snapshot(),'{results}','[]'))$$,'PT409',NULL,'Incomplete result snapshot refused');
SELECT throws_ok($$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),jsonb_set(pg_temp.review_snapshot(),'{samples}',(pg_temp.review_snapshot()->'samples')||(pg_temp.review_snapshot()->'samples')))$$,'PT409',NULL,'Duplicate sample records refused');
SELECT throws_ok($$SELECT public.approve_confirmed_review_for_actor('f6000000-0000-4000-8000-000000000005',public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),pg_temp.review_snapshot())$$,'42501',NULL,'Changed confirming actor refused');
SELECT throws_ok($q$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),pg_temp.review_snapshot()-'evidence')$q$,'22023',NULL,'Missing evidence snapshot is refused');
SELECT throws_ok($q$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),jsonb_set(pg_temp.review_snapshot(),'{evidence}','[]'))$q$,'PT409',NULL,'Empty selected evidence refused');
SELECT throws_ok($q$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),jsonb_set(pg_temp.review_snapshot(),'{evidence,0,flag_count}','99'))$q$,'PT409',NULL,'Forged selected flag count refused');
SELECT set_config('lablogic.test_review_evidence_snapshot',pg_temp.review_snapshot()::text,true);
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000027','f6000000-0000-4000-8000-000000000015','SYN','Synthetic flag added after confirmation','warning','f6000000-0000-4000-8000-000000000001');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),current_setting('lablogic.test_review_evidence_snapshot')::jsonb)$q$,'PT409',NULL,'New recorded flag invalidates selected evidence with unchanged analytical revision');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'pending_review','No review after stale evidence');
SELECT is(public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review',pg_temp.selected_review_item(),pg_temp.review_snapshot()),1,'Independent supervisor confirms current project and reviews selected row');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT set_config('lablogic.test_review_evidence_snapshot',pg_temp.review_snapshot()::text,true);
SELECT is(public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000027',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Synthetic recorded QA acknowledgement'),'f6000000-0000-4000-8000-000000000027'::uuid,'QA acknowledges stored flag without changing analytical revision');
SELECT throws_ok($q$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed',pg_temp.selected_review_item(),current_setting('lablogic.test_review_evidence_snapshot')::jsonb)$q$,'PT409',NULL,'Flag acknowledgement invalidates selected evidence');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'reviewed','No final approval on stale evidence');
SELECT set_config('lablogic.test_review_snapshot',pg_temp.review_snapshot()::text,true);
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f6000000-0000-4000-8000-000000000026','f6000000-0000-4000-8000-000000000010','WF-S3','water',current_date,public.get_my_org_id());
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed',pg_temp.selected_review_item(),current_setting('lablogic.test_review_snapshot')::jsonb)$$,'PT409',NULL,'Sample added after confirmation; no QA approval');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'reviewed','Selected result still awaits QA');
SELECT is(public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed',pg_temp.selected_review_item(),pg_temp.review_snapshot()),1,'Independent QA approves selected row after renewed confirmation of incomplete project');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000025'),'draft','Unselected draft remains unchanged');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT throws_ok($$SELECT public.approve_confirmed_review_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed','[]','{}')$$,'42501',NULL,'Other laboratory administrator cannot confirm review');
RESET ROLE;
SELECT ok(NOT has_function_privilege('anon','public.approve_confirmed_review_for_actor(uuid,uuid,uuid,public.result_status,jsonb,jsonb)','EXECUTE'),'Anonymous confirmed review forbidden');
SELECT ok(NOT has_function_privilege('service_role','public.approve_confirmed_review_for_actor(uuid,uuid,uuid,public.result_status,jsonb,jsonb)','EXECUTE'),'Service API confirmed review forbidden');
SELECT * FROM finish();
ROLLBACK;
