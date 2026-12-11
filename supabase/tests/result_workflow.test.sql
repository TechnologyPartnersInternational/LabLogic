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
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status) VALUES ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000002','f6000000-0000-4000-8000-000000000001','approved')$$,'42501',NULL,'Cannot insert an approved blank result');
SELECT lives_ok($$INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id) VALUES ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000002','f6000000-0000-4000-8000-000000000001')$$,'Admin creates an empty registration placeholder');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is_empty($$UPDATE public.results SET entered_value='99',entered_by='f6000000-0000-4000-8000-000000000006' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Unassigned department cannot claim a placeholder');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),1::bigint,'Assigned custom-department analyst sees empty placeholder');
SELECT throws_ok($$UPDATE public.results SET status='approved' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Analyst cannot skip workflow');
SELECT isnt_empty($$UPDATE public.results SET entered_value='1.2',canonical_value=1.2,entered_by='f6000000-0000-4000-8000-000000000003' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Assigned analyst claims placeholder');
SELECT throws_ok($$UPDATE public.results SET reviewed_by='f6000000-0000-4000-8000-000000000005' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Analyst cannot forge reviewer on draft');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Analyst submits saved value');
SELECT throws_ok($$UPDATE public.results SET status='reviewed' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Dual-role analyst cannot review own entry');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is_empty($$UPDATE public.results SET status='approved' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Admin alone cannot bypass review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($$UPDATE public.results SET status='reviewed',entered_value='900' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Supervisor cannot change value during review');
SELECT isnt_empty($$UPDATE public.results SET status='reviewed',reviewed_by='f6000000-0000-4000-8000-000000000005' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Assigned supervisor reviews');
SELECT is((SELECT reviewed_by FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'f6000000-0000-4000-8000-000000000004'::uuid,'Database stamps actual reviewer');
SELECT throws_ok($$UPDATE public.results SET status='approved' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Dual-role reviewer cannot approve same result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved',approved_by='f6000000-0000-4000-8000-000000000002' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Independent QA approves');
SELECT is((SELECT approved_by FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'f6000000-0000-4000-8000-000000000005'::uuid,'Database stamps actual approver');
SELECT is((SELECT entered_value FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'), '1.2','Approved value preserved');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is_empty($$UPDATE public.results SET entered_value='999' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Admin cannot edit approved result');
SELECT throws_ok($$DELETE FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Admin cannot delete approved result');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
