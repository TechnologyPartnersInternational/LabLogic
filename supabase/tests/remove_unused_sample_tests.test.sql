BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f2410000-0000-4000-8000-000000000001','Removal synthetic lab','removal-synthetic-lab'),
 ('f2410000-0000-4000-8000-000000000002','Other synthetic lab','removal-other-lab');
INSERT INTO auth.users(id,email) VALUES
 ('f2410000-0000-4000-8000-000000000003','removal-admin@synthetic.test'),
 ('f2410000-0000-4000-8000-000000000004','removal-qa@synthetic.test');
UPDATE public.profiles SET organization_id='f2410000-0000-4000-8000-000000000001'
 WHERE id IN ('f2410000-0000-4000-8000-000000000003','f2410000-0000-4000-8000-000000000004');
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
 ('f2410000-0000-4000-8000-000000000003','admin','f2410000-0000-4000-8000-000000000001'),
 ('f2410000-0000-4000-8000-000000000004','qa_officer','f2410000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f2410000-0000-4000-8000-000000000005','Synthetic client','f2410000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 ('f2410000-0000-4000-8000-000000000006','SYN-RM','Synthetic registration','f2410000-0000-4000-8000-000000000005','f2410000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('f2410000-0000-4000-8000-000000000007','SYN-RM','Synthetic method','Laboratory','f2410000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,organization_id) VALUES
 ('f2410000-0000-4000-8000-000000000008','Synthetic analyte','SYN','wet_chemistry','Synthetic','f2410000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f2410000-0000-4000-8000-000000000009','f2410000-0000-4000-8000-000000000008','surface_water','f2410000-0000-4000-8000-000000000007','mg/L',0,0,1,'f2410000-0000-4000-8000-000000000001'),
 ('f2410000-0000-4000-8000-000000000010','f2410000-0000-4000-8000-000000000008','sediment','f2410000-0000-4000-8000-000000000007','mg/kg',0,0,1,'f2410000-0000-4000-8000-000000000001');

INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,organization_id) VALUES
 ('f2410000-0000-4000-8000-000000000011','Second analyte','SYN2','wet_chemistry','Synthetic','f2410000-0000-4000-8000-000000000001'),
 ('f2410000-0000-4000-8000-000000000012','Third analyte','SYN3','wet_chemistry','Synthetic','f2410000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,decimal_places,organization_id) VALUES
 ('f2410000-0000-4000-8000-000000000013','f2410000-0000-4000-8000-000000000011','surface_water','f2410000-0000-4000-8000-000000000007','mg/L',0,0,1,'f2410000-0000-4000-8000-000000000001'),
 ('f2410000-0000-4000-8000-000000000014','f2410000-0000-4000-8000-000000000012','surface_water','f2410000-0000-4000-8000-000000000007','mg/L',0,0,1,'f2410000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.register_samples_with_tests(
 'f2410000-0000-4000-8000-000000000003','f2410000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000006',
 '[{"project_id":"f2410000-0000-4000-8000-000000000006","sample_id":"SYN-RM-001","field_id":"W1","matrix":"surface_water","collection_date":"2026-01-01"}]',
 ARRAY['f2410000-0000-4000-8000-000000000009','f2410000-0000-4000-8000-000000000013','f2410000-0000-4000-8000-000000000014']::uuid[]),1,'Registered sample has three test assignments');
SELECT is(public.register_samples_with_tests(
 'f2410000-0000-4000-8000-000000000003','f2410000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000006',
 '[{"project_id":"f2410000-0000-4000-8000-000000000006","sample_id":"SYN-RM-002","field_id":"W2","matrix":"surface_water","collection_date":"2026-01-01"}]',
 ARRAY['f2410000-0000-4000-8000-000000000009']::uuid[]),1,'Second sample has one test');
SELECT throws_ok($q$DELETE FROM public.results WHERE sample_id=(SELECT id FROM public.samples WHERE sample_id='SYN-RM-001')$q$,
 '23514',NULL,'Bulk deletion cannot leave a sample with no tests');
SELECT is((SELECT count(*) FROM public.results WHERE sample_id=(SELECT id FROM public.samples WHERE sample_id='SYN-RM-001')),3::bigint,'Bulk failure rolls back all assignments');
SELECT throws_ok($q$DELETE FROM public.results WHERE sample_id=(SELECT id FROM public.samples WHERE sample_id='SYN-RM-002')$q$,
 '23514',NULL,'Direct API cannot remove last test');
SELECT throws_ok($q$SELECT public.remove_unused_sample_test('f2410000-0000-4000-8000-000000000003',
 'f2410000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000006',r.id,r.updated_at-interval '1 second')
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.sample_id='SYN-RM-001' AND r.parameter_config_id='f2410000-0000-4000-8000-000000000013'$q$,
 'PT409',NULL,'Stale revision refused');
SELECT throws_ok($q$SELECT public.remove_unused_sample_test('f2410000-0000-4000-8000-000000000003',
 'f2410000-0000-4000-8000-000000000002','f2410000-0000-4000-8000-000000000006',r.id,r.updated_at)
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.sample_id='SYN-RM-001' AND r.parameter_config_id='f2410000-0000-4000-8000-000000000013'$q$,
 '42501',NULL,'Foreign expected lab refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2410000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.remove_unused_sample_test('f2410000-0000-4000-8000-000000000004',
 'f2410000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000006','f2410000-0000-4000-8000-000000000099',now())$q$,
 '42501',NULL,'QA-only cannot remove an assignment');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.remove_unused_sample_test('f2410000-0000-4000-8000-000000000003',
 'f2410000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000006',r.id,r.updated_at)
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.sample_id='SYN-RM-001' AND r.parameter_config_id='f2410000-0000-4000-8000-000000000013'$q$,
 'Admin can remove a genuinely unused test');
SELECT is((SELECT count(*) FROM public.results WHERE sample_id=(SELECT id FROM public.samples WHERE sample_id='SYN-RM-001')),2::bigint,'Other assignments retained');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE organization_id='f2410000-0000-4000-8000-000000000001'
 AND entity_type='results' AND action='delete' AND user_id='f2410000-0000-4000-8000-000000000003'
 AND previous_value->>'parameter_config_id'='f2410000-0000-4000-8000-000000000013'),1::bigint,'Successful deletion retains accountable audit snapshot');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
-- Offline synthetic setup only: simulate a historical recorded value subsequently cleared.
UPDATE public.results SET entered_value='12',canonical_value=12,entered_unit='mg/L',canonical_unit='mg/L',entered_at=now()
 WHERE sample_id=(SELECT id FROM public.samples WHERE sample_id='SYN-RM-001') AND parameter_config_id='f2410000-0000-4000-8000-000000000014';
UPDATE public.results SET entered_value=NULL,canonical_value=NULL,entered_unit=NULL,canonical_unit=NULL,entered_at=NULL
 WHERE sample_id=(SELECT id FROM public.samples WHERE sample_id='SYN-RM-001') AND parameter_config_id='f2410000-0000-4000-8000-000000000014';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f2410000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.remove_unused_sample_test('f2410000-0000-4000-8000-000000000003',
 'f2410000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000006',r.id,r.updated_at)
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.sample_id='SYN-RM-001' AND r.parameter_config_id='f2410000-0000-4000-8000-000000000014'$q$,
 '42501',NULL,'Cleared row with analytical history remains protected');
SELECT is((SELECT count(*) FROM public.results WHERE sample_id=(SELECT id FROM public.samples WHERE sample_id='SYN-RM-001')),2::bigint,'Evidence refusal leaves assignments unchanged');
-- SMP-11 shares the isolated sample registration fixture and rolls back with it.
SELECT lives_ok($q$SELECT public.correct_sample_registration_labels(auth.uid(),public.get_my_org_id(),
 'f2410000-0000-4000-8000-000000000006',id,updated_at,'W2-corrected','Corrected station','2 m')
 FROM public.samples WHERE sample_id='SYN-RM-002'$q$,'Admin can correct registration labels before analysis');
SELECT is((SELECT location FROM public.samples WHERE sample_id='SYN-RM-002'),'Corrected station','Station persisted');
SELECT is((SELECT field_id FROM public.samples WHERE sample_id='SYN-RM-002'),'W2-corrected','Field label persisted');
SELECT is((SELECT depth FROM public.samples WHERE sample_id='SYN-RM-002'),'2 m','Depth persisted');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_type='samples' AND action='update' AND user_id=auth.uid()
 AND previous_value->>'field_id'='W2' AND new_value->>'field_id'='W2-corrected'
 AND new_value->>'location'='Corrected station' AND created_at IS NOT NULL),1::bigint,'Correction records old/new labels, actor and time');
SELECT is((SELECT count(*) FROM public.results WHERE sample_id=(SELECT id FROM public.samples WHERE sample_id='SYN-RM-002')),1::bigint,'Assignment unchanged');
SELECT throws_ok($q$SELECT public.correct_sample_registration_labels(auth.uid(),public.get_my_org_id(),
 'f2410000-0000-4000-8000-000000000006',id,updated_at-interval '1 second','Stale','New','3 m')
 FROM public.samples WHERE sample_id='SYN-RM-002'$q$,'PT409',NULL,'Stale correction refused');
SELECT throws_ok($q$SELECT public.correct_sample_registration_labels(auth.uid(),'f2410000-0000-4000-8000-000000000002',
 'f2410000-0000-4000-8000-000000000006',id,updated_at,'Foreign','New','3 m')
 FROM public.samples WHERE sample_id='SYN-RM-002'$q$,'42501',NULL,'Foreign lab refused');
SELECT throws_ok($q$UPDATE public.samples SET field_id='Rewrite history' WHERE sample_id='SYN-RM-001'$q$,
 '42501',NULL,'Direct update cannot relabel sample with prior analytical history');
-- Prior relationships must remain protected even when the current parent is NULL.
INSERT INTO public.samples(id,project_id,sample_id,field_id,matrix,collection_date,organization_id,sample_type) VALUES
 ('f2410000-0000-4000-8000-000000000021','f2410000-0000-4000-8000-000000000006','SYN-RM-NATIVE','Native original','surface_water',current_date,'f2410000-0000-4000-8000-000000000001','grab'),
 ('f2410000-0000-4000-8000-000000000022','f2410000-0000-4000-8000-000000000006','SYN-RM-DUP','Duplicate original','surface_water',current_date,'f2410000-0000-4000-8000-000000000001','DUP');
SELECT lives_ok($q$SELECT public.set_qc_parent_sample_at_revision(auth.uid(),public.get_my_org_id(),
 'f2410000-0000-4000-8000-000000000022',NULL,NULL,'f2410000-0000-4000-8000-000000000021','Synthetic documented pairing')$q$,
 'Actual revision-bound QC pairing recorded before analysis');
SELECT throws_ok($q$UPDATE public.samples SET field_id='Rewrite active parent' WHERE sample_id='SYN-RM-NATIVE'$q$,
 '42501',NULL,'Current native relationship blocks direct relabel');
SELECT lives_ok($q$SELECT public.set_qc_parent_sample_at_revision(auth.uid(),public.get_my_org_id(),id,qc_parent_sample_id,qc_paired_at,NULL,'Synthetic documented unpairing')
 FROM public.samples WHERE sample_id='SYN-RM-DUP'$q$,'Actual revision-bound unpairing recorded');
SELECT ok((SELECT qc_parent_sample_id IS NULL AND qc_paired_at IS NOT NULL AND qc_pair_reason='Synthetic documented unpairing'
 FROM public.samples WHERE sample_id='SYN-RM-DUP'),'Unpaired child retains metadata');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_type='samples' AND action='update'
 AND previous_value->>'qc_parent_sample_id'='f2410000-0000-4000-8000-000000000021'
 AND new_value->>'qc_parent_sample_id' IS NULL),1::bigint,'Unpairing retains former native relationship in audit');
SELECT throws_ok($q$SELECT public.correct_sample_registration_labels(auth.uid(),public.get_my_org_id(),
 'f2410000-0000-4000-8000-000000000006',id,updated_at,'Rewrite unpaired duplicate','New','3 m')
 FROM public.samples WHERE sample_id='SYN-RM-DUP'$q$,'42501',NULL,'Unpaired child cannot be relabelled by RPC');
SELECT throws_ok($q$SELECT public.correct_sample_registration_labels(auth.uid(),public.get_my_org_id(),
 'f2410000-0000-4000-8000-000000000006',id,updated_at,'Rewrite former native','New','3 m')
 FROM public.samples WHERE sample_id='SYN-RM-NATIVE'$q$,'42501',NULL,'Former native cannot be relabelled after last child unpaired');
SELECT throws_ok($q$UPDATE public.samples SET location='Rewrite unpaired' WHERE sample_id='SYN-RM-DUP'$q$,
 '42501',NULL,'Direct update cannot bypass former child protection');
SELECT throws_ok($q$UPDATE public.samples SET depth='3 m' WHERE sample_id='SYN-RM-NATIVE'$q$,
 '42501',NULL,'Direct update cannot bypass former native protection');
SELECT ok((SELECT field_id='Native original' AND location IS NULL AND depth IS NULL FROM public.samples WHERE sample_id='SYN-RM-NATIVE')
 AND (SELECT field_id='Duplicate original' AND location IS NULL AND depth IS NULL FROM public.samples WHERE sample_id='SYN-RM-DUP'),
 'Both historical labels remain unchanged');
SET LOCAL "request.jwt.claims" TO '{"sub":"f2410000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.correct_sample_registration_labels(auth.uid(),public.get_my_org_id(),
 'f2410000-0000-4000-8000-000000000006',id,updated_at,'QA rewrite','New','3 m')
 FROM public.samples WHERE sample_id='SYN-RM-002'$q$,'42501',NULL,'QA-only correction refused');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
