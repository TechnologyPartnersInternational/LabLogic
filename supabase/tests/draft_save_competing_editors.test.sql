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

-- #27/#28: two assigned analysts, two real result placeholders, exact original
-- revision and an atomic batch containing an existing but stale second row.
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f6100000-0000-4000-8000-000000000016','f6100000-0000-4000-8000-000000000010','WF-S2','water',current_date,'f6100000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,updated_at)
 VALUES ('f6100000-0000-4000-8000-000000000015','f6100000-0000-4000-8000-000000000011','f6100000-0000-4000-8000-000000000014','f6100000-0000-4000-8000-000000000002','f6100000-0000-4000-8000-000000000001','draft','2000-01-01T00:00:00Z'),
 ('f6100000-0000-4000-8000-000000000017','f6100000-0000-4000-8000-000000000016','f6100000-0000-4000-8000-000000000014','f6100000-0000-4000-8000-000000000002','f6100000-0000-4000-8000-000000000001','draft','2000-01-01T00:00:00Z');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.results WHERE id IN ('f6100000-0000-4000-8000-000000000015','f6100000-0000-4000-8000-000000000017')),2::bigint,'Same-department competing analyst can see both unclaimed placeholders');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt','2000-01-01T00:00:00Z','patch',jsonb_build_object('entered_value','25.00','canonical_value',25,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false)))),1,'First assigned analyst claims the empty result through the actual browser RPC');
SELECT ok((SELECT entered_by=auth.uid() AND entered_value='25.00' AND canonical_value=25 AND updated_at<>'2000-01-01T00:00:00Z'::timestamptz FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'Claim records exact precision and new revision');
DO $capture$ BEGIN
 PERFORM set_config('lablogic.test_claimed_revision',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015')::text,true);
END; $capture$;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt','2000-01-01T00:00:00Z','patch',jsonb_build_object('entered_value','99','canonical_value',99,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false))))$q$,'PT409',NULL,'A second assigned analyst cannot overwrite the claimed draft using the originally observed version');
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt',current_setting('lablogic.test_claimed_revision'),'patch',jsonb_build_object('entered_value','99','canonical_value',99,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false))))$q$,'PT409',NULL,'Knowing the current version does not authorize rewriting a colleague’s measured draft');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt','2000-01-01T00:00:00Z','patch',jsonb_build_object('entered_value','99','canonical_value',99,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false))))$q$,'PT409',NULL,'Original analyst’s stale second editor cannot overwrite the current revision');
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('analyst_notes','Must roll back')),
 jsonb_build_object('id','f6100000-0000-4000-8000-000000000017','expectedUpdatedAt','1999-01-01T00:00:00Z','patch',jsonb_build_object('entered_value','12','canonical_value',12,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false))))$q$,'PT409',NULL,'A stale existing second row rolls back the first update');
SELECT ok((SELECT analyst_notes IS NULL AND entered_value='25.00' FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'First result is unchanged after mixed batch rejection');
SELECT ok((SELECT entered_value IS NULL AND entered_by='f6100000-0000-4000-8000-000000000002'::uuid FROM public.results WHERE id='f6100000-0000-4000-8000-000000000017'),'Second placeholder was not claimed by the failed transaction');
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('analyst_notes','Confirmed comment')),
 jsonb_build_object('id','f6100000-0000-4000-8000-000000000017','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000017'),'patch',jsonb_build_object('entered_value','12','canonical_value',12,'entered_unit','mg/L','canonical_unit','mg/L','qualifier',NULL,'is_below_mdl',false)))),2,'Fresh two-row batch saves all rows in one transaction');
SELECT ok((SELECT entered_value='25.00' AND analyst_notes='Confirmed comment' AND entered_by=auth.uid() FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'Original measured value and actor survive note update');
SELECT ok((SELECT entered_value='12' AND canonical_value=12 AND entered_by=auth.uid() FROM public.results WHERE id='f6100000-0000-4000-8000-000000000017'),'Second result records the analyst who claimed it');
-- #37: direct table and RPC must reject a saved change without a fresh reason.
SELECT throws_ok($q$UPDATE public.results SET entered_value='26',canonical_value=26 WHERE id='f6100000-0000-4000-8000-000000000015'$q$,'23514',NULL,'Direct saved value change requires a new reason');
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('entered_value','26','canonical_value',26))))$q$,'23514',NULL,'Ordinary saved edit RPC requires a reason');
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('entered_value','26','canonical_value',26,'draft_edit_reason','Transcription correction')))),1,'Reasoned saved change accepted');
SELECT ok((SELECT entered_value='26' AND draft_edit_number=1 AND draft_edit_reason='Transcription correction' FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'Reason and new sequence stored with value');
SELECT throws_ok($q$UPDATE public.results SET entered_value='27',canonical_value=27 WHERE id='f6100000-0000-4000-8000-000000000015'$q$,'23514',NULL,'Old reason cannot silently authorize another edit');
RESET ROLE;
SELECT ok(EXISTS(SELECT 1 FROM public.audit_logs WHERE entity_type='results' AND entity_id='f6100000-0000-4000-8000-000000000015' AND user_id='f6100000-0000-4000-8000-000000000003' AND previous_value->>'entered_value'='25.00' AND new_value->>'entered_value'='26' AND new_value->>'draft_edit_reason'='Transcription correction'),'Audit retains exact old/new value, actual actor and reason');
SELECT ok(EXISTS(SELECT 1 FROM public.audit_logs WHERE entity_type='results' AND entity_id='f6100000-0000-4000-8000-000000000015' AND user_id='f6100000-0000-4000-8000-000000000003' AND previous_value->>'entered_by'='f6100000-0000-4000-8000-000000000002' AND new_value->>'entered_by'='f6100000-0000-4000-8000-000000000003'),'Audit retains registration owner and actual measuring analyst');
SELECT ok(NOT EXISTS(SELECT 1 FROM public.audit_logs WHERE entity_type='results' AND entity_id='f6100000-0000-4000-8000-000000000015' AND (user_id='f6100000-0000-4000-8000-000000000006' OR new_value->>'analyst_notes'='Must roll back')),'Rejected edits did not create committed audit records');

-- #25: invalid API requests are not merely a browser validation error.
-- A forged numeric point, qualifier or unit must not become evidence.
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',
 jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000017','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000017'),
 'patch',jsonb_build_object('entered_value','abc 12,5','canonical_value',NULL,'qualifier',NULL,'is_below_mdl',false))))$q$,'23514',NULL,'Malformed numeric text rejected by real draft RPC');
SELECT throws_ok($q$UPDATE public.results SET entered_value='12.5',canonical_value=100 WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'23514',NULL,'Direct update cannot forge the canonical point');
SELECT throws_ok($q$UPDATE public.results SET entered_value='ND',canonical_value=0,qualifier='ND',is_below_mdl=true WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'23514',NULL,'ND cannot be a forged zero');
SELECT throws_ok($q$UPDATE public.results SET entered_value='12',canonical_value=12,qualifier='below_mdl',is_below_mdl=true WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'23514',NULL,'False detection qualifier rejected');
SELECT throws_ok($q$UPDATE public.results SET entered_unit='ug/L' WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'23514',NULL,'Unapproved unit conversion rejected');
SELECT throws_ok($q$UPDATE public.results SET entered_value='0.0000001',canonical_value=0,qualifier='below_mdl',is_below_mdl=true WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'23514',NULL,'Rounded-away nonzero measurement rejected');
SELECT throws_ok($q$UPDATE public.results SET entered_value='Infinity',canonical_value=NULL WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'23514',NULL,'Infinity is not a measurement');
SELECT throws_ok($q$UPDATE public.results SET entered_value='1e999',canonical_value=NULL WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'23514',NULL,'Overflow spelling refused');
SELECT ok((SELECT entered_value='12' AND canonical_value=12 AND qualifier IS NULL FROM public.results WHERE id='f6100000-0000-4000-8000-000000000017'),'Rejected attempts preserve saved measurement');
SELECT throws_ok($q$SELECT public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(
 jsonb_build_object('id','f6100000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('analyst_notes','Invalid batch must roll back')),
 jsonb_build_object('id','f6100000-0000-4000-8000-000000000017','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000017'),'patch',jsonb_build_object('entered_value','ND','canonical_value',0,'qualifier','ND','is_below_mdl',true))))$q$,'23514',NULL,'Invalid second analytical row rolls back the complete batch');
SELECT ok((SELECT analyst_notes='Confirmed comment' FROM public.results WHERE id='f6100000-0000-4000-8000-000000000015'),'First row is unchanged after malformed second row');
SELECT lives_ok($q$UPDATE public.results SET entered_value='<0.1',canonical_value=NULL,qualifier='<',is_below_mdl=true,draft_edit_reason='Synthetic representation correction',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'Explicit MDL bound retains original text without point substitution');
SELECT lives_ok($q$UPDATE public.results SET entered_value='ND',canonical_value=NULL,qualifier='ND',is_below_mdl=true,draft_edit_reason='Synthetic representation correction',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'ND stores no numeric zero');
SELECT lives_ok($q$UPDATE public.results SET entered_value='0.01',canonical_value=0.01,qualifier='below_mdl',is_below_mdl=true,draft_edit_reason='Synthetic representation correction',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'Measured below-MDL point remains distinct from ND');
SELECT lives_ok($q$UPDATE public.results SET entered_value='0.1',canonical_value=0.1,qualifier='below_loq',is_below_mdl=false,draft_edit_reason='Synthetic representation correction',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'Exactly MDL is below LOQ, not below MDL');
SELECT lives_ok($q$UPDATE public.results SET entered_value='0.5',canonical_value=0.5,qualifier=NULL,is_below_mdl=false,draft_edit_reason='Synthetic representation correction',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'Exactly LOQ is unqualified');
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000017','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000017'),'patch',jsonb_build_object('entered_value',NULL,'canonical_value',NULL,'entered_unit',NULL,'canonical_unit',NULL,'qualifier',NULL,'is_below_mdl',false,'draft_edit_reason','Synthetic clear correction')))),1,'Existing result can be cleared through the actual RPC');
SELECT ok((SELECT entered_value IS NULL AND canonical_value IS NULL AND qualifier IS NULL AND entered_unit IS NULL AND canonical_unit IS NULL AND entered_at IS NULL AND NOT is_below_mdl FROM public.results WHERE id='f6100000-0000-4000-8000-000000000017'),'Clear is truly blank rather than zero');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
-- Distinct configurations exercise the database's result-type dispatch.
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id,result_type) VALUES
 ('f6100000-0000-4000-8000-000000000018','Synthetic count','WF-CFU','wet_chemistry','Synthetic','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000001','cfu'),
 ('f6100000-0000-4000-8000-000000000019','Synthetic presence','WF-PA','wet_chemistry','Synthetic','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000001','presence_absence'),
 ('f6100000-0000-4000-8000-000000000025','Synthetic nitrate as N','WF-N','wet_chemistry','Synthetic','f6100000-0000-4000-8000-000000000007','f6100000-0000-4000-8000-000000000001','numeric');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES
 ('f6100000-0000-4000-8000-000000000020','f6100000-0000-4000-8000-000000000018','water','f6100000-0000-4000-8000-000000000012','CFU/100 mL',1,2,'f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000021','f6100000-0000-4000-8000-000000000019','water','f6100000-0000-4000-8000-000000000012','Presence/Absence',0,0,'f6100000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,allowed_units,mdl,loq,min_value,max_value,organization_id) VALUES
 ('f6100000-0000-4000-8000-000000000026','f6100000-0000-4000-8000-000000000025','water','f6100000-0000-4000-8000-000000000012','mg/L as N',ARRAY['ug/L as N','ng/L as N'],0.1,0.5,0,1000,'f6100000-0000-4000-8000-000000000001');
UPDATE public.parameter_configs SET min_value=0,max_value=1000 WHERE id='f6100000-0000-4000-8000-000000000020';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status) VALUES
 ('f6100000-0000-4000-8000-000000000022','f6100000-0000-4000-8000-000000000016','f6100000-0000-4000-8000-000000000020','f6100000-0000-4000-8000-000000000003','f6100000-0000-4000-8000-000000000001','draft'),
 ('f6100000-0000-4000-8000-000000000023','f6100000-0000-4000-8000-000000000016','f6100000-0000-4000-8000-000000000021','f6100000-0000-4000-8000-000000000003','f6100000-0000-4000-8000-000000000001','draft'),
 ('f6100000-0000-4000-8000-000000000027','f6100000-0000-4000-8000-000000000016','f6100000-0000-4000-8000-000000000026','f6100000-0000-4000-8000-000000000003','f6100000-0000-4000-8000-000000000001','draft');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$UPDATE public.results SET entered_value='-2',canonical_value=-2 WHERE id='f6100000-0000-4000-8000-000000000022'$q$,'23514',NULL,'Negative count refused');
SELECT throws_ok($q$UPDATE public.results SET entered_value='1001',canonical_value=1001 WHERE id='f6100000-0000-4000-8000-000000000022'$q$,'23514',NULL,'Configured maximum enforced at the database boundary');
SELECT throws_ok($q$INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value) VALUES ('f6100000-0000-4000-8000-000000000024','f6100000-0000-4000-8000-000000000011','f6100000-0000-4000-8000-000000000020',auth.uid(),public.get_my_org_id(),'draft','abc',NULL)$q$,'23514',NULL,'Direct result insertion cannot bypass representation checks');
SELECT lives_ok($q$UPDATE public.results SET entered_value='7.50x10^1',canonical_value=75 WHERE id='f6100000-0000-4000-8000-000000000022'$q$,'Exact microbiology scientific count accepted');
SELECT ok((SELECT entered_value='7.50x10^1' AND canonical_value=75 AND canonical_unit='CFU/100 mL' AND entered_unit=canonical_unit FROM public.results WHERE id='f6100000-0000-4000-8000-000000000022'),'Count notation and configured unit retained');
SELECT lives_ok($q$UPDATE public.results SET entered_value='TNTC',canonical_value=NULL,qualifier='TNTC',is_below_mdl=false,draft_edit_reason='Synthetic count correction',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000022'$q$,'TNTC remains qualitative, never a made-up count');
SELECT lives_ok($q$UPDATE public.results SET entered_value='Nil',canonical_value=NULL,qualifier='Nil',is_below_mdl=false,draft_edit_reason='Synthetic Nil correction',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000022'$q$,'Nil count stores original notation without numeric or ND substitution');
SELECT ok((SELECT entered_value='Nil' AND canonical_value IS NULL AND qualifier='Nil' AND NOT is_below_mdl FROM public.results WHERE id='f6100000-0000-4000-8000-000000000022'),'Nil remains distinct from ND and zero');
SELECT throws_ok($q$UPDATE public.results SET entered_value='Nil',canonical_value=0,qualifier='Nil',is_below_mdl=false,draft_edit_reason='Forged Nil',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000022'$q$,'23514',NULL,'Nil cannot be forged as zero');
SELECT throws_ok($q$UPDATE public.results SET entered_value='Nil',canonical_value=NULL WHERE id='f6100000-0000-4000-8000-000000000023'$q$,'23514','Enter Present or Absent','Unapproved qualitative convention refused');
SELECT lives_ok($q$UPDATE public.results SET entered_value='Present',canonical_value=NULL,qualifier='present',is_below_mdl=false WHERE id='f6100000-0000-4000-8000-000000000023'$q$,'Presence result preserves exact text and qualifier');
SELECT throws_ok($q$UPDATE public.results SET entered_value='Absent',canonical_value=0,qualifier='absent' WHERE id='f6100000-0000-4000-8000-000000000023'$q$,'23514','Recorded value, numeric representation or qualifier disagree; re-enter the result','Qualitative absence cannot be forged as a numeric zero');


SELECT throws_ok($q$UPDATE public.results SET entered_value='1500',canonical_value=1500,entered_unit='ug/L as N',canonical_unit='mg/L as N',qualifier=NULL,is_below_mdl=false WHERE id='f6100000-0000-4000-8000-000000000027'$q$,'23514',NULL,'Forged conversion refused');
SELECT throws_ok($q$UPDATE public.results SET entered_value='1',canonical_value=1000,entered_unit='g/L as N',canonical_unit='mg/L as N',qualifier=NULL,is_below_mdl=false WHERE id='f6100000-0000-4000-8000-000000000027'$q$,'23514',NULL,'Unapproved compatible unit refused');
SELECT throws_ok($q$UPDATE public.results SET entered_value='1500',canonical_value=1.5,entered_unit='ug/L as NO3',canonical_unit='mg/L as N',qualifier=NULL,is_below_mdl=false WHERE id='f6100000-0000-4000-8000-000000000027'$q$,'23514',NULL,'Contradictory species basis refused');
SELECT throws_ok($q$UPDATE public.results SET entered_value='0.0001',canonical_value=0,entered_unit='ug/L as N',canonical_unit='mg/L as N',qualifier='below_mdl',is_below_mdl=true WHERE id='f6100000-0000-4000-8000-000000000027'$q$,'23514',NULL,'Alternative measurement cannot be silently rounded to zero');
SELECT throws_ok($q$UPDATE public.results SET entered_value='ND',canonical_value=NULL,entered_unit='ug/L as N',canonical_unit='mg/L as N',qualifier='ND',is_below_mdl=true WHERE id='f6100000-0000-4000-8000-000000000027'$q$,'23514',NULL,'Non-detect must use reporting unit');
SELECT lives_ok($q$UPDATE public.results SET entered_value='50.00',canonical_value=0.05,entered_unit='ug/L as N',canonical_unit='mg/L as N',qualifier='below_mdl',is_below_mdl=true WHERE id='f6100000-0000-4000-8000-000000000027'$q$,'Canonical converted value classified below MDL');
SELECT lives_ok($q$UPDATE public.results SET entered_value='100',canonical_value=0.1,entered_unit='ug/L as N',canonical_unit='mg/L as N',qualifier='below_loq',is_below_mdl=false,draft_edit_reason='Synthetic alternate-unit correction',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000027'$q$,'Canonical converted value classified below LOQ');
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6100000-0000-4000-8000-000000000027','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6100000-0000-4000-8000-000000000027'),'patch',jsonb_build_object('entered_value','1500.000','entered_unit','ug/L as N','canonical_unit','mg/L as N','canonical_value',1.5,'qualifier',NULL,'is_below_mdl',false,'draft_edit_reason','Synthetic final conversion')))),1,'Actual browser RPC preserves approved alternative-unit measurement');
SELECT ok((SELECT entered_value='1500.000' AND entered_unit='ug/L as N' AND canonical_unit='mg/L as N' AND canonical_value=1.5 FROM public.results WHERE id='f6100000-0000-4000-8000-000000000027'),'Exact original and canonical representation stored separately');

-- RES-07/08/09: prove qualitative count evidence survives independent review,
-- approval, project release and the actual immutable-certificate source.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.profiles SET full_name=CASE id
 WHEN 'f6100000-0000-4000-8000-000000000002' THEN 'Synthetic release officer'
 WHEN 'f6100000-0000-4000-8000-000000000005' THEN 'Synthetic QA'
 ELSE full_name END
 WHERE id IN ('f6100000-0000-4000-8000-000000000002','f6100000-0000-4000-8000-000000000005');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT lives_ok($q$UPDATE public.results SET entered_value='ND',canonical_value=NULL,qualifier='ND',is_below_mdl=true,draft_edit_reason='Synthetic ND correction after clearing',draft_edit_number=draft_edit_number+1 WHERE id='f6100000-0000-4000-8000-000000000017'$q$,'Store a distinct non-detect alongside Nil');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','f6100000-0000-4000-8000-000000000007',
 (SELECT jsonb_agg(jsonb_build_object('id',id,'expectedUpdatedAt',updated_at)) FROM public.results WHERE id IN (
 'f6100000-0000-4000-8000-000000000015','f6100000-0000-4000-8000-000000000017','f6100000-0000-4000-8000-000000000022','f6100000-0000-4000-8000-000000000023','f6100000-0000-4000-8000-000000000027'))),5,'Submit the actual measured and qualitative rows');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','pending_review','approve',
 (SELECT jsonb_agg(jsonb_build_object('id',id,'expectedUpdatedAt',updated_at)) FROM public.results WHERE id IN (
 'f6100000-0000-4000-8000-000000000015','f6100000-0000-4000-8000-000000000017','f6100000-0000-4000-8000-000000000022','f6100000-0000-4000-8000-000000000023','f6100000-0000-4000-8000-000000000027'))),5,'Independent supervisor reviews the actual rows');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','reviewed','approve',
 (SELECT jsonb_agg(jsonb_build_object('id',id,'expectedUpdatedAt',updated_at)) FROM public.results WHERE id IN (
 'f6100000-0000-4000-8000-000000000015','f6100000-0000-4000-8000-000000000017','f6100000-0000-4000-8000-000000000022','f6100000-0000-4000-8000-000000000023','f6100000-0000-4000-8000-000000000027'))),5,'Independent QA approves without numeric substitution');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.release_project_for_actor(auth.uid(),public.get_my_org_id(),'f6100000-0000-4000-8000-000000000010','Synthetic mixed-result release')$q$,'Release the completed mixed-result project');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT ok((SELECT analytical_value->>'entered_value'='Nil' AND analytical_value->>'qualifier'='Nil'
 AND analytical_value->'canonical_value'='null'::jsonb AND analytical_value->'is_below_mdl'='false'::jsonb
 FROM public.result_approval_snapshots WHERE result_id='f6100000-0000-4000-8000-000000000022'),'Immutable approval snapshot preserves Nil without a point or ND flag');
SELECT ok((SELECT analytical_value->>'entered_value'='ND' AND analytical_value->>'qualifier'='ND'
 AND analytical_value->'canonical_value'='null'::jsonb AND analytical_value->'is_below_mdl'='true'::jsonb
 FROM public.result_approval_snapshots WHERE result_id='f6100000-0000-4000-8000-000000000017'),'Immutable approval snapshot separately retains ND');
CREATE TEMP TABLE scientific_count_manifest AS SELECT public.certificate_source(
 'f6100000-0000-4000-8000-000000000005','f6100000-0000-4000-8000-000000000010',true)::jsonb AS manifest;
SELECT ok((SELECT v->'analytical_value'->>'entered_value'='Nil' AND v->'analytical_value'->>'qualifier'='Nil'
 AND v->'analytical_value'->'canonical_value_text'='null'::jsonb
 AND v->'analytical_value'->'canonical_value'='null'::jsonb AND v->'analytical_value'->'is_below_mdl'='false'::jsonb
 FROM scientific_count_manifest m CROSS JOIN LATERAL jsonb_array_elements(m.manifest->'results') v
 WHERE v->>'result_id'='f6100000-0000-4000-8000-000000000022'),'Certificate source preserves both null representations and the Nil qualifier');
SELECT ok((SELECT v->'analytical_value'->>'entered_value'='ND' AND v->'analytical_value'->>'qualifier'='ND'
 AND v->'analytical_value'->'canonical_value_text'='null'::jsonb AND v->'analytical_value'->'is_below_mdl'='true'::jsonb
 FROM scientific_count_manifest m CROSS JOIN LATERAL jsonb_array_elements(m.manifest->'results') v
 WHERE v->>'result_id'='f6100000-0000-4000-8000-000000000017'),'Certificate source retains distinct ND evidence');
SELECT ok((SELECT analytical_value->>'entered_value'='1500.000' AND analytical_value->>'entered_unit'='ug/L as N'
 AND analytical_value->>'canonical_unit'='mg/L as N' AND (analytical_value->>'canonical_value')::numeric=1.5
 AND metadata->'allowed_units' @> '["ug/L as N"]'::jsonb FROM public.result_approval_snapshots WHERE result_id='f6100000-0000-4000-8000-000000000027'),'Approval snapshot preserves both measurement bases and the approved alternatives');
SELECT ok((SELECT v->'analytical_value'->>'entered_value'='1500.000' AND v->'analytical_value'->>'entered_unit'='ug/L as N'
 AND v->'analytical_value'->>'canonical_unit'='mg/L as N' AND (v->'analytical_value'->>'canonical_value_text')::numeric=1.5
 FROM scientific_count_manifest m CROSS JOIN LATERAL jsonb_array_elements(m.manifest->'results') v WHERE v->>'result_id'='f6100000-0000-4000-8000-000000000027'),'Immutable certificate source uses canonical reporting value but retains original measurement and unit');
SELECT * FROM finish();
ROLLBACK;
