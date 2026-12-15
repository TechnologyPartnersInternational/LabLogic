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

-- One sample has two configurations with the same parameter and abbreviation,
-- plus a different department's assignment. Analyst A must see both tests
-- even when analyst B entered one result, but never the private value.
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f6000000-0000-4000-8000-000000000031','WF-M2','Second method','EPA','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES ('f6000000-0000-4000-8000-000000000032','f6000000-0000-4000-8000-000000000013','water','f6000000-0000-4000-8000-000000000031','mg/L',0.1,0.5,'f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000033','Other department parameter','OD-P','wet_chemistry','Physico-Chemical','f6000000-0000-4000-8000-000000000008','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES ('f6000000-0000-4000-8000-000000000034','f6000000-0000-4000-8000-000000000033','water','f6000000-0000-4000-8000-000000000012','mg/L',0.1,0.5,'f6000000-0000-4000-8000-000000000001');
-- Remove extra supervisor grant from analyst A.
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000003' AND role='lab_supervisor';
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000004','wet_chemistry_analyst','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit)
 VALUES ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','1.2',1.2,'mg/L','mg/L');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit)
 VALUES ('f6000000-0000-4000-8000-000000000035','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000032','f6000000-0000-4000-8000-000000000004','f6000000-0000-4000-8000-000000000001','2.4',2.4,'mg/L','mg/L');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit)
 VALUES ('f6000000-0000-4000-8000-000000000036','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000034','f6000000-0000-4000-8000-000000000006','f6000000-0000-4000-8000-000000000001','3.5',3.5,'mg/L','mg/L');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
CREATE TEMP VIEW work_order_a AS SELECT public.department_work_order_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007') AS doc;
SELECT is(jsonb_array_length((SELECT doc->'assignments' FROM work_order_a)),2,'Analyst-only gets both assigned configurations');
SELECT is((SELECT count(DISTINCT a->>'method_code') FROM work_order_a,jsonb_array_elements(doc->'assignments') a),2::bigint,'Distinct methods are not merged');
SELECT ok(NOT EXISTS(SELECT 1 FROM work_order_a,jsonb_array_elements(doc->'assignments') a WHERE a ?| array['entered_value','canonical_value','analyst_notes','status','entered_by']),'No analytical values, notes, status or identity disclosed');
SELECT throws_ok($q$SELECT public.department_work_order_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000008')$q$,'42501',NULL,'Unassigned department denied');
SELECT throws_ok($q$SELECT public.department_work_order_for_actor('f6000000-0000-4000-8000-000000000004',public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')$q$,'42501',NULL,'Stale actor denied');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is(jsonb_array_length(public.department_work_order_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000008')->'assignments'),1,'Other department gets only its own test');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.department_work_order_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')$q$,'42501',NULL,'Cross-lab admin denied');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.department_work_order_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')$q$,'42501',NULL,'QA-only with no department assignment denied');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is(jsonb_array_length(public.department_work_order_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007')->'assignments'),2,'Lab admin can generate department A order');
SELECT is(jsonb_array_length(public.department_work_order_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000008')->'assignments'),1,'Lab admin can generate department B order separately');
SELECT ok(NOT has_function_privilege('anon','public.department_work_order_for_actor(uuid,uuid,uuid,uuid)','EXECUTE'),'Anonymous execution denied');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
