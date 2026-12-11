BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(5);

INSERT INTO auth.users(id,email) VALUES ('f2300000-0000-4000-8000-000000000002','admin@qc-samples.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f2300000-0000-4000-8000-000000000001','QC Laboratory','qc-samples-lab');
UPDATE public.profiles SET organization_id='f2300000-0000-4000-8000-000000000001' WHERE id='f2300000-0000-4000-8000-000000000002';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f2300000-0000-4000-8000-000000000002','admin','f2300000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f2300000-0000-4000-8000-000000000003','QC Client','f2300000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f2300000-0000-4000-8000-000000000004','QC-TEST','QC Test','f2300000-0000-4000-8000-000000000003','f2300000-0000-4000-8000-000000000001');

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2300000-0000-4000-8000-000000000002","role":"authenticated"}';

SELECT lives_ok($$
  INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id,sample_type)
  SELECT 'f2300000-0000-4000-8000-000000000004','QC-'||code,'water',current_date,
    'f2300000-0000-4000-8000-000000000001',code
  FROM unnest(ARRAY['grab','composite','CS','FB','TB','EB','DUP','MS','MSD']) AS codes(code)
$$,'Admin can register ordinary and all supported QC sample types');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f2300000-0000-4000-8000-000000000004'),9::bigint,'All nine types persist');
SELECT is((SELECT sample_type FROM public.samples WHERE project_id='f2300000-0000-4000-8000-000000000004' AND sample_id='QC-DUP'),'DUP','Duplicate classification is retained');
SELECT throws_ok($$
  INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id,sample_type)
  VALUES ('f2300000-0000-4000-8000-000000000004','QC-invalid','water',current_date,'f2300000-0000-4000-8000-000000000001','qc')
$$,'23514',NULL,'Unclassified QC sample is refused');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f2300000-0000-4000-8000-000000000004'),9::bigint,'Invalid classification does not create a sample');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
