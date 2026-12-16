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


INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES
 ('f6000000-0000-4000-8000-000000000041','f6000000-0000-4000-8000-000000000010','WF-B','water',current_date,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000042','f6000000-0000-4000-8000-000000000010','WF-AB','water',current_date,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000043','f6000000-0000-4000-8000-000000000010','WF-NONE','water',current_date,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000044','f6000000-0000-4000-8000-000000000010','WF-LEGACY','water',current_date,'f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES
 ('f6000000-0000-4000-8000-000000000033','Other department parameter','OD-P','wet_chemistry','Physico-Chemical','f6000000-0000-4000-8000-000000000008','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES
 ('f6000000-0000-4000-8000-000000000034','f6000000-0000-4000-8000-000000000033','water','f6000000-0000-4000-8000-000000000012','mg/L',0.1,0.5,'f6000000-0000-4000-8000-000000000001');
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000003' AND role='lab_supervisor';
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000004' AND role='qa_officer';
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000006' AND role<>'lab_supervisor';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status) VALUES
 ('f6000000-0000-4000-8000-000000000051','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','draft'),
 ('f6000000-0000-4000-8000-000000000052','f6000000-0000-4000-8000-000000000041','f6000000-0000-4000-8000-000000000034','f6000000-0000-4000-8000-000000000006','f6000000-0000-4000-8000-000000000001','draft'),
 ('f6000000-0000-4000-8000-000000000053','f6000000-0000-4000-8000-000000000042','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','draft'),
 ('f6000000-0000-4000-8000-000000000054','f6000000-0000-4000-8000-000000000042','f6000000-0000-4000-8000-000000000034','f6000000-0000-4000-8000-000000000006','f6000000-0000-4000-8000-000000000001','draft');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit)
 VALUES ('f6000000-0000-4000-8000-000000000055','f6000000-0000-4000-8000-000000000044','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','draft','2.5',2.5,'mg/L','mg/L');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(jsonb_array_length(public.department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')->'samples'),3,'Supervisor sees three assigned samples');
SELECT is((SELECT x->>'state' FROM jsonb_array_elements(public.department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')->'samples') x WHERE x->>'lab_id'='WF-LEGACY'),'underway_unrecorded','Historical work not backdated');
SELECT throws_ok($q$SELECT public.start_department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',ARRAY['f6000000-0000-4000-8000-000000000011']::uuid[])$q$,'PT409',NULL,'Partial or stale selection refused');
SELECT throws_ok($q$SELECT public.start_department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000008',ARRAY['f6000000-0000-4000-8000-000000000041']::uuid[])$q$,'42501',NULL,'Supervisor outside department denied');
SELECT lives_ok($q$SELECT public.start_department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',ARRAY['f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000042']::uuid[])$q$,'Department A starts exact eligible set');
SELECT throws_ok($q$SELECT public.start_department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',ARRAY['f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000042']::uuid[])$q$,'PT409',NULL,'Duplicate start cannot replace date');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f6000000-0000-4000-8000-000000000010' AND department_analysis_starts ? 'f6000000-0000-4000-8000-000000000007'),2::bigint,'Only A assignments marked');
SELECT is((SELECT count(*) FROM public.samples WHERE id IN ('f6000000-0000-4000-8000-000000000041','f6000000-0000-4000-8000-000000000043') AND status='received' AND department_analysis_starts='{}'),2::bigint,'B-only and unassigned samples unchanged');
SELECT ok((SELECT department_analysis_starts->'f6000000-0000-4000-8000-000000000007'->>'started_by'='f6000000-0000-4000-8000-000000000004' AND status='in_progress' AND (department_analysis_starts->'f6000000-0000-4000-8000-000000000007'->>'started_at')::timestamptz IS NOT NULL FROM public.samples WHERE id='f6000000-0000-4000-8000-000000000011'),'Actual actor and timestamp recorded');
CREATE TEMP TABLE original_start AS SELECT department_analysis_starts doc FROM public.samples WHERE id='f6000000-0000-4000-8000-000000000042';
SELECT ok(EXISTS (SELECT 1 FROM public.audit_logs WHERE entity_type='samples' AND entity_id='f6000000-0000-4000-8000-000000000011' AND user_id='f6000000-0000-4000-8000-000000000004' AND new_value->'department_analysis_starts' ? 'f6000000-0000-4000-8000-000000000007'),'Existing sample audit records commencement');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is((SELECT x->>'state' FROM jsonb_array_elements(public.department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000008')->'samples') x WHERE x->>'lab_id'='WF-AB'),'ready','Shared physical sample remains ready in B');
SELECT lives_ok($q$SELECT public.start_department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000008',ARRAY['f6000000-0000-4000-8000-000000000041','f6000000-0000-4000-8000-000000000042']::uuid[])$q$,'B starts independently');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')$q$,'42501',NULL,'Analyst-only cannot use supervisor commencement');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')$q$,'42501',NULL,'Cross-laboratory admin denied');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.start_department_analysis_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',ARRAY['f6000000-0000-4000-8000-000000000011']::uuid[])$q$,'42501',NULL,'QA-only not granted a new operational role');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($q$UPDATE public.samples SET department_analysis_starts='{}' WHERE id='f6000000-0000-4000-8000-000000000042'$q$,'42501',NULL,'Direct admin overwrite denied');
SELECT throws_ok($q$SELECT public.department_analysis_for_actor('f6000000-0000-4000-8000-000000000004',public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')$q$,'42501',NULL,'Stale actor denied');
RESET ROLE;
SELECT ok((SELECT s.department_analysis_starts @> t.doc AND s.department_analysis_starts ? 'f6000000-0000-4000-8000-000000000008' FROM public.samples s CROSS JOIN original_start t WHERE s.id='f6000000-0000-4000-8000-000000000042'),'B leaves original A commencement unchanged');
SELECT is((SELECT count(*) FROM public.results WHERE sample_id IN (SELECT id FROM public.samples WHERE project_id='f6000000-0000-4000-8000-000000000010') AND status='draft'),5::bigint,'No analytical result status changed');
SELECT ok((SELECT analysis_start_date IS NULL FROM public.projects WHERE id='f6000000-0000-4000-8000-000000000010'),'No invented project-wide date');
SELECT ok(NOT has_function_privilege('anon','public.start_department_analysis_for_actor(uuid,uuid,uuid,uuid,uuid[])','EXECUTE'),'Anonymous start denied');
-- Model a historical completed project only in this rolled-back synthetic fixture.
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.projects SET status='completed',results_issued_date=current_date,released_at=clock_timestamp()
 WHERE id='f6000000-0000-4000-8000-000000000010';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.start_department_analysis_for_actor(auth.uid(),public.get_my_org_id(),
 'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',
 ARRAY['f6000000-0000-4000-8000-000000000011']::uuid[])$q$,'42501',NULL,'Released project cannot restart');
SELECT ok(EXISTS(SELECT 1 FROM jsonb_array_elements(public.export_released_project_records(
 'f6000000-0000-4000-8000-000000000010')::jsonb->'samples') s
 WHERE s->>'id'='f6000000-0000-4000-8000-000000000042'
 AND s->'department_analysis_starts' ? 'f6000000-0000-4000-8000-000000000007'
 AND s->'department_analysis_starts' ? 'f6000000-0000-4000-8000-000000000008'),
 'Authorized released-project archive retains both departmental start records');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;

