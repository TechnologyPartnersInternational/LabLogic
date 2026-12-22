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
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
