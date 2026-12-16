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


DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000003' AND role='lab_supervisor';
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000004' AND role='qa_officer';
-- Historical synthetic draft: a different entry timestamp detects accidental re-dating.
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,entered_at)
 VALUES('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','draft','1.2',1.2,'mg/L','mg/L','2000-01-01T00:00:00Z');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('analyst_notes','Pre-submission comment')))),1,'Analyst saves a comment before first submission using actual browser RPC');
SELECT ok((SELECT entered_value='1.2' AND canonical_value=1.2 AND entered_at='2000-01-01T00:00:00Z'::timestamptz AND analyst_notes='Pre-submission comment' FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Comment-only save retains measurement and entry date');
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt','1999-01-01T00:00:00Z','patch',jsonb_build_object('analyst_notes','Stale note'))))$q$,'PT409',NULL,'Stale draft revision refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('analyst_notes','Supervisor overwrite'))))$q$,'PT409',NULL,'Supervisor cannot rewrite analyst draft note');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')))),1,'Comment travels with actual submission');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is((SELECT analyst_notes FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Pre-submission comment','Assigned supervisor sees exact saved comment');
RESET ROLE;
SELECT ok(EXISTS(SELECT 1 FROM public.audit_logs WHERE entity_type='results' AND entity_id='f6000000-0000-4000-8000-000000000015' AND user_id='f6000000-0000-4000-8000-000000000003' AND new_value->>'analyst_notes'='Pre-submission comment'),'Audit retains authenticated note change');
SELECT * FROM finish();
ROLLBACK;

