BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(15);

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
SELECT lives_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),NULL,(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'Synthetic recorded duplicate') $test$,'Admin records explicit duplicate pair');
SELECT is((SELECT qc_parent_sample_id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),'Native sample reference persisted');
SELECT is((SELECT qc_paired_by FROM public.samples WHERE sample_id='QC-DUP'),'f2300000-0000-4000-8000-000000000002'::uuid,'Actor is bound to authenticated user');
SELECT throws_ok($test$ UPDATE public.samples SET qc_pair_reason='Forged' WHERE sample_id='QC-DUP' $test$,
 '42501','Use the controlled QC pairing operation','Direct metadata forgery refused');
SELECT throws_ok($test$ UPDATE public.samples SET sample_type='CS' WHERE sample_id='QC-grab' $test$,
 '23514','Remove the QC relationship before changing sample context','Native classification cannot silently invalidate a pair');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),NULL,(SELECT id FROM public.samples WHERE sample_id='QC-composite'),'Stale edit') $test$,
 '40001','QC relationship changed; refresh and retry','Stale pair editor refused');
SELECT throws_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-MS'),NULL,(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),'Invalid QC parent') $test$,
 '23514','Select an ordinary sample from the same laboratory, project and matrix','QC specimen cannot be native parent');
SELECT is((SELECT count(*) FROM public.get_duplicate_qc_comparison('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'))),0::bigint,'No results cannot imply QC pass');
SELECT lives_ok($test$ SELECT public.set_qc_parent_sample('f2300000-0000-4000-8000-000000000002','f2300000-0000-4000-8000-000000000001',(SELECT id FROM public.samples WHERE sample_id='QC-DUP'),(SELECT id FROM public.samples WHERE sample_id='QC-grab'),NULL,'Synthetic documented removal') $test$,'Pair removal records reason');
SELECT is((SELECT qc_pair_reason FROM public.samples WHERE sample_id='QC-DUP'),'Synthetic documented removal','Removal evidence retained');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
