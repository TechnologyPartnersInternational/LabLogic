BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES ('f6100000-0000-4000-8000-000000000002','admin@draft-editors.test'),('f6100000-0000-4000-8000-000000000003','analyst@draft-editors.test'),('f6100000-0000-4000-8000-000000000004','supervisor@draft-editors.test'),('f6100000-0000-4000-8000-000000000005','qa@draft-editors.test'),('f6100000-0000-4000-8000-000000000006','other@draft-editors.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6100000-0000-4000-8000-000000000001','Draft Editors Lab','draft-editors-lab');
UPDATE public.profiles SET organization_id='f6100000-0000-4000-8000-000000000001' WHERE id IN ('f6100000-0000-4000-8000-000000000002','f6100000-0000-4000-8000-000000000003','f6100000-0000-4000-8000-000000000004','f6100000-0000-4000-8000-000000000005','f6100000-0000-4000-8000-000000000006');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f6100000-0000-4000-8000-000000000007','Custom A','custom-a','f6100000-0000-4000-8000-000000000001'),('f6100000-0000-4000-8000-000000000008','Custom B','custom-b','f6100000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f6100000-0000-4000-8000-000000000002','admin',NULL,'f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000003','wet_chemistry_analyst','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000003','lab_supervisor','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000004','lab_supervisor','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000004','qa_officer',NULL,'f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000005','qa_officer',NULL,'f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000006','wet_chemistry_analyst','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f6100000-0000-4000-8000-000000000009','Client','f6100000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f6100000-0000-4000-8000-000000000010','WF-1','Workflow','f6100000-0000-4000-8000-000000000009','f6100000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f6100000-0000-4000-8000-000000000011','f6100000-0000-4000-8000-000000000010','WF-S1','water',current_date,'f6100000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f6100000-0000-4000-8000-000000000012','WF-M','Method','EPA','f6100000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES ('f6100000-0000-4000-8000-000000000013','Workflow parameter','WF-P','wet_chemistry','Physico-Chemical','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES ('f6100000-0000-4000-8000-000000000014','f6100000-0000-4000-8000-000000000013','water','f6100000-0000-4000-8000-000000000012','mg/L',0.1,0.5,'f6100000-0000-4000-8000-000000000001');

-- Independent measured draft, actor A, authorized supervisor, receiving analyst B.
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000003","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl)
 VALUES('f6100000-0000-4000-8000-000000000015','f6100000-0000-4000-8000-000000000011','f6100000-0000-4000-8000-000000000014',auth.uid(),public.get_my_org_id(),'draft','25.00',25,'mg/L','mg/L',false);
DO $capture$ BEGIN PERFORM set_config('lablogic.test_handover_revision',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015')::text,true); END; $capture$;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),0::bigint,'Receiving analyst cannot read a colleague draft before transfer');
SELECT throws_ok($q$SELECT public.transfer_draft_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000015',current_setting('lablogic.test_handover_revision')::timestamptz,auth.uid(),'Self claim')$q$,'42501',NULL,'Analyst cannot self-authorize handover');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.draft_handover_candidates_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000015',current_setting('lablogic.test_handover_revision')::timestamptz)),1::bigint,'Only another active assigned analyst is eligible');
SELECT throws_ok($q$SELECT public.transfer_draft_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000008','f6100000-0000-4000-8000-000000000015',current_setting('lablogic.test_handover_revision')::timestamptz,'f6100000-0000-4000-8000-000000000006','Wrong department')$q$,'42501',NULL,'Unrelated department denied');
SELECT throws_ok($q$SELECT public.transfer_draft_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000015',current_setting('lablogic.test_handover_revision')::timestamptz,'f6100000-0000-4000-8000-000000000005','QA not analyst')$q$,'42501',NULL,'Unassigned recipient denied');
SELECT throws_ok($q$SELECT public.transfer_draft_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000015',current_setting('lablogic.test_handover_revision')::timestamptz,'f6100000-0000-4000-8000-000000000006','  ')$q$,'23514',NULL,'Blank reason denied');
SELECT is(public.transfer_draft_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000015',current_setting('lablogic.test_handover_revision')::timestamptz,'f6100000-0000-4000-8000-000000000006','Approved shift handover')->>'entered_by','f6100000-0000-4000-8000-000000000006','Authorized transfer assigns receiving analyst');
SELECT throws_ok($q$SELECT public.transfer_draft_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000015',current_setting('lablogic.test_handover_revision')::timestamptz,'f6100000-0000-4000-8000-000000000003','Stale replay')$q$,'PT409',NULL,'Stale transfer refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT ok((SELECT entered_value='25.00' AND canonical_value=25 AND draft_handover_history->0->>'from_actor'='f6100000-0000-4000-8000-000000000003' AND draft_handover_history->0->>'authorized_by'='f6100000-0000-4000-8000-000000000004' FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'Receiving analyst sees unchanged original measurement and both actors');
SELECT throws_ok($q$UPDATE public.results SET draft_handover_history='[]'::jsonb WHERE id='f6100000-0000-4000-8000-000000000015'$q$,'42501',NULL,'Cannot erase original actor');
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('entered_value','26','canonical_value',26,'draft_edit_reason','Independent bench correction')))),1,'Receiving analyst may make a reasoned correction');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015')))),1,'Receiving analyst can submit the corrected result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$UPDATE public.results SET status='reviewed' WHERE id='f6100000-0000-4000-8000-000000000015'$q$,'42501',NULL,'Former analytical owner with supervisor role cannot review own measurement');
RESET ROLE;
SELECT ok(EXISTS(SELECT 1 FROM public.audit_logs WHERE entity_type='results' AND entity_id='f6100000-0000-4000-8000-000000000015' AND user_id='f6100000-0000-4000-8000-000000000004' AND previous_value->>'entered_by'='f6100000-0000-4000-8000-000000000003' AND new_value->>'entered_by'='f6100000-0000-4000-8000-000000000006'),'Immutable audit retains original owner, recipient and authorizer');
SELECT ok(EXISTS(SELECT 1 FROM public.audit_logs WHERE entity_type='results' AND entity_id='f6100000-0000-4000-8000-000000000015' AND user_id='f6100000-0000-4000-8000-000000000006' AND previous_value->>'entered_value'='25.00' AND new_value->>'entered_value'='26' AND new_value->>'draft_edit_reason'='Independent bench correction'),'Correction audit retains actual correcting actor and reason');
SELECT * FROM finish();
ROLLBACK;
