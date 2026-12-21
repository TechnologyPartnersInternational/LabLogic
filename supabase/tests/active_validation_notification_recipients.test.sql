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

-- Separate identities: remove the fixture's combined role grants for this test.
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000003' AND role='lab_supervisor';
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000004' AND role='qa_officer';
-- Independent QA-only acknowledgement of stored flags, not analytical approval.
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit)
 VALUES('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','1.2',1.2,'mg/L','mg/L');
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id,created_at)
 VALUES('f6000000-0000-4000-8000-000000000016','f6000000-0000-4000-8000-000000000015','SYN','Synthetic recorded warning','warning','f6000000-0000-4000-8000-000000000001','2000-01-01T00:00:00Z'),
 ('f6000000-0000-4000-8000-000000000018','f6000000-0000-4000-8000-000000000015','SYN2','Another recorded warning','warning','f6000000-0000-4000-8000-000000000001','2000-01-01T00:00:00Z');

-- The trigger must create exact recipient rows, not merely hide incorrectly
-- addressed rows through RLS. Verify separate analyst, QA and admin sessions.
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000016' AND link='/results' AND type='warning' AND user_id=auth.uid()),1::bigint,'Assigned analyst receives exactly one warning with an allowed route');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000016' AND link='/validations' AND type='warning' AND user_id=auth.uid()),1::bigint,'QA receives exact warning with validation dashboard route');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000016' AND link='/validations' AND type='warning' AND user_id=auth.uid()),1::bigint,'Administrator receives exact warning with validation dashboard route');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000016'),0::bigint,'Foreign laboratory administrator sees no warning');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000016'),3::bigint,'Exactly three addressed rows, no unrelated supervisor or foreign recipient');
-- Role change: historical result ownership alone is not an active assignment.
DELETE FROM public.user_roles WHERE user_id='f6000000-0000-4000-8000-000000000003' AND role='wet_chemistry_analyst';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000031','f6000000-0000-4000-8000-000000000015','REASSIGNED','Synthetic warning after assignment removal','warning','f6000000-0000-4000-8000-000000000001');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000031'),2::bigint,'No new notice to former analyst, both admin and QA remain informed');
SELECT ok(NOT EXISTS(SELECT 1 FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000031' AND user_id='f6000000-0000-4000-8000-000000000003'),'Historical entry owner without assignment receives no new warning');
-- Restore the assignment and combine a QA grant; one notice with QA route.
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f6000000-0000-4000-8000-000000000003','wet_chemistry_analyst','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000003','qa_officer',NULL,'f6000000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000032','f6000000-0000-4000-8000-000000000015','COMBINED','Synthetic combined-role warning','warning','f6000000-0000-4000-8000-000000000001');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000032'),3::bigint,'Combined roles do not duplicate delivery');
SELECT is((SELECT link FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000032' AND user_id='f6000000-0000-4000-8000-000000000003'),'/validations','Combined QA and analyst receives validation dashboard destination');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.deactivate_laboratory_staff(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000003','Synthetic departure')$q$,'Deactivate historical result owner without rewriting evidence');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000033','f6000000-0000-4000-8000-000000000015','INACTIVE','Synthetic warning after departure','warning','f6000000-0000-4000-8000-000000000001');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000033'),2::bigint,'Suspended staff receive no new warning');
SELECT ok(NOT EXISTS(SELECT 1 FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000033' AND user_id='f6000000-0000-4000-8000-000000000003'),'Inactive historical owner excluded from delivery');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000016'),3::bigint,'Existing inbox records remain unchanged after role removal and deactivation');
SELECT * FROM finish();
ROLLBACK;
