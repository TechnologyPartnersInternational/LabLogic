BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f3310000-0000-4000-8000-000000000001','Synthetic privacy lab','privacy-lab-a'),
 ('f3310000-0000-4000-8000-000000000002','Synthetic other privacy lab','privacy-lab-b');
INSERT INTO auth.users(id,email) VALUES
 ('f3310000-0000-4000-8000-000000000003','privacy-analyst@synthetic.test'),
 ('f3310000-0000-4000-8000-000000000004','privacy-admin@synthetic.test'),
 ('f3310000-0000-4000-8000-000000000005','privacy-supervisor@synthetic.test'),
 ('f3310000-0000-4000-8000-000000000006','privacy-qa@synthetic.test'),
 ('f3310000-0000-4000-8000-000000000007','privacy-other-admin@synthetic.test');
UPDATE public.profiles SET organization_id='f3310000-0000-4000-8000-000000000001'
 WHERE id IN ('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000005','f3310000-0000-4000-8000-000000000006');
UPDATE public.profiles SET organization_id='f3310000-0000-4000-8000-000000000002' WHERE id='f3310000-0000-4000-8000-000000000007';
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3310000-0000-4000-8000-000000000008','Privacy test department','privacy-department','f3310000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,organization_id,department_id) VALUES
 ('f3310000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008'),
 ('f3310000-0000-4000-8000-000000000004','admin','f3310000-0000-4000-8000-000000000001',NULL),
 ('f3310000-0000-4000-8000-000000000005','lab_supervisor','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000008'),
 ('f3310000-0000-4000-8000-000000000006','qa_officer','f3310000-0000-4000-8000-000000000001',NULL),
 ('f3310000-0000-4000-8000-000000000007','admin','f3310000-0000-4000-8000-000000000002',NULL);
INSERT INTO public.clients(id,name,contact_name,email,phone,address,organization_id) VALUES
 ('f3310000-0000-4000-8000-000000000009','Privacy client A','Private contact A','privacy-a@synthetic.test','00001','Private address A','f3310000-0000-4000-8000-000000000001'),
 ('f3310000-0000-4000-8000-000000000010','Privacy client B','Private contact B','privacy-b@synthetic.test','00002','Private address B','f3310000-0000-4000-8000-000000000002');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 ('f3310000-0000-4000-8000-000000000011','PRIV-A','Operational instructions','f3310000-0000-4000-8000-000000000009','f3310000-0000-4000-8000-000000000001'),
 ('f3310000-0000-4000-8000-000000000012','PRIV-B','Other operational instructions','f3310000-0000-4000-8000-000000000010','f3310000-0000-4000-8000-000000000002');
INSERT INTO auth.users(id,email) VALUES ('f3310000-0000-4000-8000-000000000013','privacy-unassigned@synthetic.test');
UPDATE public.profiles SET organization_id='f3310000-0000-4000-8000-000000000001' WHERE id='f3310000-0000-4000-8000-000000000013';
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3310000-0000-4000-8000-000000000014','Other privacy department','privacy-other-department','f3310000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,organization_id,department_id) VALUES ('f3310000-0000-4000-8000-000000000013','wet_chemistry_analyst','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000014');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f3310000-0000-4000-8000-000000000016','f3310000-0000-4000-8000-000000000011','PRIV-S1','water',current_date,'f3310000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3310000-0000-4000-8000-000000000017','PRIV-M','Method','EPA','f3310000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id)
 VALUES ('f3310000-0000-4000-8000-000000000018','Privacy parameter','PRIV-P','wet_chemistry','Physico-Chemical','f3310000-0000-4000-8000-000000000008','f3310000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,significant_figures,organization_id)
 VALUES ('f3310000-0000-4000-8000-000000000019','f3310000-0000-4000-8000-000000000018','water','f3310000-0000-4000-8000-000000000017','mg/L',0.1,0.5,3,'f3310000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.clients),0::bigint,'Analyst cannot read full client records, even in own laboratory');
SELECT is((SELECT code FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),'PRIV-A','Analyst retains own operational project');
SELECT is((SELECT c.email FROM public.projects p LEFT JOIN public.clients c ON p.client_id=c.id WHERE p.id='f3310000-0000-4000-8000-000000000011'),NULL::text,'Project relationship does not leak client contact');
SELECT is((SELECT count(*) FROM public.projects WHERE code='PRIV-B'),0::bigint,'Analyst cannot read foreign project');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is((SELECT array_agg(name ORDER BY name) FROM public.clients),ARRAY['Privacy client A']::text[],'Administrator reads only own clients');
SELECT is((SELECT email FROM public.clients WHERE id='f3310000-0000-4000-8000-000000000009'),'privacy-a@synthetic.test','Administrator retains own commercial contact');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is((SELECT array_agg(name ORDER BY name) FROM public.clients),ARRAY['Privacy client A']::text[],'Supervisor retains authorized own operational contact');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is((SELECT array_agg(name ORDER BY name) FROM public.clients),ARRAY['Privacy client A']::text[],'QA retains own report preparation contact');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000007","role":"authenticated"}';
SELECT is((SELECT array_agg(name ORDER BY name) FROM public.clients),ARRAY['Privacy client B']::text[],'Other administrator reads only own clients');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT lives_ok($q$INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id)
 VALUES ('f3310000-0000-4000-8000-000000000020','f3310000-0000-4000-8000-000000000016','f3310000-0000-4000-8000-000000000019','f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001')$q$,'Create assigned result placeholder');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.get_operational_client_name_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011'),NULL::text,'Default denies name even to assigned analyst');
SELECT throws_ok($q$SELECT public.set_project_client_name_visibility_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011','f3310000-0000-4000-8000-000000000009',(SELECT updated_at FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),false,true,'Need name')$q$,'42501',NULL,'Analyst cannot authorize name disclosure');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$UPDATE public.projects SET analyst_client_name_visible=true WHERE id='f3310000-0000-4000-8000-000000000011'$q$,'42501',NULL,'Supervisor cannot bypass authorization action');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($q$UPDATE public.projects SET analyst_client_name_visible=true WHERE id='f3310000-0000-4000-8000-000000000011'$q$,'42501',NULL,'Admin cannot bypass audited authorization');
SELECT throws_ok($q$SELECT public.set_project_client_name_visibility_for_actor('f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011','f3310000-0000-4000-8000-000000000009',(SELECT updated_at FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),false,true,' ')$q$,'22023',NULL,'Operational reason is mandatory');
SELECT throws_ok($q$SELECT public.set_project_client_name_visibility_for_actor('f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000012','f3310000-0000-4000-8000-000000000010',(SELECT updated_at FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000012'),false,true,'Need name')$q$,'42501',NULL,'Foreign project authorization refused');
SELECT is(public.set_project_client_name_visibility_for_actor('f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011','f3310000-0000-4000-8000-000000000009',(SELECT updated_at FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),false,true,'Operational sample identity'),true,'Authorized administrator enables name only');
SELECT throws_ok($q$SELECT public.set_project_client_name_visibility_for_actor('f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011','f3310000-0000-4000-8000-000000000009',(SELECT updated_at FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),false,true,'Stale editor')$q$,'PT409',NULL,'Stale disclosure state is refused');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_type='project_client_visibility' AND entity_id='f3310000-0000-4000-8000-000000000011' AND user_id='f3310000-0000-4000-8000-000000000004' AND reason='Operational sample identity'),1::bigint,'Reason and actor are recorded');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.get_operational_client_name_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011'),'Privacy client A','Assigned analyst receives only client name');
SELECT is((SELECT count(*) FROM public.clients),0::bigint,'Authorization does not enable full client record');
SELECT is(public.get_operational_client_name_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000012'),NULL::text,'No foreign project name');
SELECT is(public.get_operational_client_name_for_actor('f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011'),NULL::text,'Forged actor returns no name');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000013","role":"authenticated"}';
SELECT is(public.get_operational_client_name_for_actor('f3310000-0000-4000-8000-000000000013','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011'),NULL::text,'Unassigned analyst cannot receive name');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.set_project_client_name_visibility_for_actor('f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011','f3310000-0000-4000-8000-000000000009',(SELECT updated_at FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),true,false,'Name no longer needed'),false,'Administrator withdraws disclosure');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.get_operational_client_name_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011'),NULL::text,'Withdrawal denies previously authorized name');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.set_project_client_name_visibility_for_actor('f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011','f3310000-0000-4000-8000-000000000009',(SELECT updated_at FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),false,true,'Name needed'),true,'Administrator can reauthorize');
RESET ROLE;
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3310000-0000-4000-8000-000000000015','Replacement client','f3310000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT lives_ok($q$UPDATE public.projects SET client_id='f3310000-0000-4000-8000-000000000015' WHERE id='f3310000-0000-4000-8000-000000000011'$q$,'Project client changes');
SELECT is((SELECT analyst_client_name_visible FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),false,'Client replacement revokes previous grant');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.get_operational_client_name_for_actor('f3310000-0000-4000-8000-000000000003','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011'),NULL::text,'New client is not automatically disclosed');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3310000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.set_project_client_name_visibility_for_actor('f3310000-0000-4000-8000-000000000004','f3310000-0000-4000-8000-000000000001','f3310000-0000-4000-8000-000000000011','f3310000-0000-4000-8000-000000000015',(SELECT updated_at FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),false,true,'Authorized replacement'),true,'Replacement name requires fresh authorization');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.projects SET status='archived' WHERE id='f3310000-0000-4000-8000-000000000011';
SELECT is((SELECT analyst_client_name_visible FROM public.projects WHERE id='f3310000-0000-4000-8000-000000000011'),false,'Closing operational project automatically withdraws grant');
SELECT ok(NOT has_function_privilege('anon','public.get_operational_client_name_for_actor(uuid,uuid,uuid)','EXECUTE'),'Anonymous name disclosure forbidden');
SELECT * FROM finish();
ROLLBACK;
