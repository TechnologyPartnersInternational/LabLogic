BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES ('f6300000-0000-4000-8000-000000000002','admin@scoped-report.test'),('f6300000-0000-4000-8000-000000000003','analyst@scoped-report.test'),('f6300000-0000-4000-8000-000000000004','supervisor@scoped-report.test'),('f6300000-0000-4000-8000-000000000005','qa@scoped-report.test'),('f6300000-0000-4000-8000-000000000006','other@scoped-report.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6300000-0000-4000-8000-000000000001','Scoped Reporting Lab','scoped-report-test-lab');
UPDATE public.profiles SET organization_id='f6300000-0000-4000-8000-000000000001' WHERE id IN ('f6300000-0000-4000-8000-000000000002','f6300000-0000-4000-8000-000000000003','f6300000-0000-4000-8000-000000000004','f6300000-0000-4000-8000-000000000005','f6300000-0000-4000-8000-000000000006');
UPDATE public.profiles SET full_name=CASE id WHEN 'f6300000-0000-4000-8000-000000000002'::uuid THEN 'Synthetic Release Officer' WHEN 'f6300000-0000-4000-8000-000000000005'::uuid THEN 'Synthetic QA' ELSE 'Synthetic staff' END
 WHERE organization_id='f6300000-0000-4000-8000-000000000001';
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f6300000-0000-4000-8000-000000000007','Custom A','custom-a','f6300000-0000-4000-8000-000000000001'),('f6300000-0000-4000-8000-000000000008','Custom B','custom-b','f6300000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f6300000-0000-4000-8000-000000000002','admin',NULL,'f6300000-0000-4000-8000-000000000001'),
 ('f6300000-0000-4000-8000-000000000003','wet_chemistry_analyst','f6300000-0000-4000-8000-000000000007','f6300000-0000-4000-8000-000000000001'),
 ('f6300000-0000-4000-8000-000000000003','lab_supervisor','f6300000-0000-4000-8000-000000000007','f6300000-0000-4000-8000-000000000001'),
 ('f6300000-0000-4000-8000-000000000004','lab_supervisor','f6300000-0000-4000-8000-000000000007','f6300000-0000-4000-8000-000000000001'),
 ('f6300000-0000-4000-8000-000000000004','qa_officer',NULL,'f6300000-0000-4000-8000-000000000001'),
 ('f6300000-0000-4000-8000-000000000005','qa_officer',NULL,'f6300000-0000-4000-8000-000000000001'),
 ('f6300000-0000-4000-8000-000000000006','wet_chemistry_analyst','f6300000-0000-4000-8000-000000000008','f6300000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f6300000-0000-4000-8000-000000000009','Client','f6300000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f6300000-0000-4000-8000-000000000010','WF-1','Workflow','f6300000-0000-4000-8000-000000000009','f6300000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f6300000-0000-4000-8000-000000000011','f6300000-0000-4000-8000-000000000010','WF-S1','water',current_date,'f6300000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f6300000-0000-4000-8000-000000000012','WF-M','Method','EPA','f6300000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES ('f6300000-0000-4000-8000-000000000013','Workflow parameter','WF-P','wet_chemistry','Physico-Chemical','f6300000-0000-4000-8000-000000000007','f6300000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES ('f6300000-0000-4000-8000-000000000014','f6300000-0000-4000-8000-000000000013','water','f6300000-0000-4000-8000-000000000012','mg/L',0.1,0.5,'f6300000-0000-4000-8000-000000000001');
-- A valid independently approved result. Additional incomplete fixtures are
-- created and removed in the privileged local seed session only.
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,reviewed_by,reviewed_at,approved_by,approved_at,entered_value,canonical_value,organization_id,status)
 VALUES ('f6300000-0000-4000-8000-000000000015','f6300000-0000-4000-8000-000000000011','f6300000-0000-4000-8000-000000000014','f6300000-0000-4000-8000-000000000003','f6300000-0000-4000-8000-000000000004',now(),'f6300000-0000-4000-8000-000000000005',now(),'0',0,'f6300000-0000-4000-8000-000000000001','approved');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f6300000-0000-4000-8000-000000000016','f6300000-0000-4000-8000-000000000010','NO-TESTS','water',current_date,'f6300000-0000-4000-8000-000000000001');

INSERT INTO auth.users(id,email) VALUES ('f6300000-0000-4000-8000-000000000022','foreign@scoped.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6300000-0000-4000-8000-000000000021','Other Lab','scoped-other-lab');
UPDATE public.profiles SET organization_id='f6300000-0000-4000-8000-000000000021',full_name='Other QA' WHERE id='f6300000-0000-4000-8000-000000000022';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f6300000-0000-4000-8000-000000000022','qa_officer','f6300000-0000-4000-8000-000000000021');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.reopen_approval_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010',r.id,r.updated_at,r.approved_at,'Legacy evidence requires new independent approval') FROM public.results r WHERE r.sample_id='f6300000-0000-4000-8000-000000000011'$q$,'QA reopens first legacy result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010',
 (SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at,'patch',jsonb_build_object('entered_value','1.2','canonical_value',1.2,'draft_edit_reason','Synthetic legacy measurement reconfirmation','entered_unit','mg/L','canonical_unit','mg/L','is_below_mdl',false,'analysis_date',CASE WHEN s.sample_id='WF-S1' THEN current_date ELSE NULL END,'batch_id',CASE WHEN s.sample_id='WF-S1' THEN 'B-RELEASE-1' ELSE 'B-RELEASE-2' END,'instrument_id',CASE WHEN s.sample_id='WF-S1' THEN 'I-RELEASE-1' ELSE NULL END)) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f6300000-0000-4000-8000-000000000010')),1,'Analyst confirms both synthetic measurements');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','f6300000-0000-4000-8000-000000000007',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f6300000-0000-4000-8000-000000000010')),1,'Submit recovered drafts');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','pending_review','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f6300000-0000-4000-8000-000000000010')),1,'Independent supervisor review');
SELECT throws_ok($q$SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','reviewed','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at)) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000015'))$q$,'42501',NULL,'Supervisor QA combination cannot finally approve own review');
SELECT throws_ok($q$SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','reviewed','return_supervisor',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at,'reason','Self-review return attempt')) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000015'))$q$,'42501',NULL,'Combined supervisor QA cannot use QA return on own review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','reviewed','return_supervisor',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at,'reason','   ')) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000015'))$q$,'22023',NULL,'Blank deficiency reason refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','reviewed','return_supervisor',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at,'reason','Review deficiency: verify method record')) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000015')),1,'QA returns review deficiency to supervisor');
SELECT is((SELECT status::text FROM public.results WHERE id='f6300000-0000-4000-8000-000000000015'),'pending_review','No return to analyst draft');
SELECT is((SELECT entered_value FROM public.results WHERE id='f6300000-0000-4000-8000-000000000015'),'1.2','Value retained');
SELECT ok((SELECT reviewed_by IS NULL AND reviewed_at IS NULL AND approved_by IS NULL AND rejected_by=auth.uid() AND rejection_reason='Review deficiency: verify method record' FROM public.results WHERE id='f6300000-0000-4000-8000-000000000015'),'Old review cleared; accountable QA reason retained');
SELECT is((SELECT count(*) FROM public.result_feedback_history_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','f6300000-0000-4000-8000-000000000015',(SELECT updated_at FROM public.results WHERE id='f6300000-0000-4000-8000-000000000015')) WHERE event_kind='rejected' AND from_status='reviewed' AND to_status='pending_review'),1::bigint,'Feedback history exposes audited return route');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$UPDATE public.results SET entered_value='4.5' WHERE id='f6300000-0000-4000-8000-000000000015' AND status='pending_review'$q$,'42501',NULL,'Dual-role original analyst cannot edit a supervisor-returned result');
SELECT is((SELECT entered_value FROM public.results WHERE id='f6300000-0000-4000-8000-000000000015'),'1.2','Analyst cannot edit supervisor-returned row');
SELECT throws_ok($q$SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','pending_review','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at)) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000015'))$q$,'42501',NULL,'Analyst supervisor combination cannot review own result');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6300000-0000-4000-8000-000000000015' AND title='Result returned for supervisory review' AND user_id='f6300000-0000-4000-8000-000000000004' AND source_user_id='f6300000-0000-4000-8000-000000000005'),1::bigint,'Assigned supervisor receives accountable QA notice');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6300000-0000-4000-8000-000000000015' AND title='Result returned for supervisory review' AND user_id IN ('f6300000-0000-4000-8000-000000000003','f6300000-0000-4000-8000-000000000006')),0::bigint,'Original analyst and unrelated department do not receive supervisory return notice');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','pending_review','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at)) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000015')),1,'Assigned supervisor performs renewed review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','reviewed','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at)) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000015')),1,'Independent QA can approve after renewed review');
SELECT is((SELECT entered_value FROM public.results WHERE id='f6300000-0000-4000-8000-000000000015'),'1.2','Reapproval retains analytical value');
RESET ROLE;

-- ROLE-09 / ROLE-16: positively exercise both dual-role combinations on
-- another analyst's result, keeping all three accountable actors distinct.
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO auth.users(id,email) VALUES ('f6300000-0000-4000-8000-000000000023','independent-analyst@scoped-report.test');
UPDATE public.profiles SET organization_id='f6300000-0000-4000-8000-000000000001',full_name='Independent synthetic analyst' WHERE id='f6300000-0000-4000-8000-000000000023';
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES ('f6300000-0000-4000-8000-000000000023','wet_chemistry_analyst','f6300000-0000-4000-8000-000000000007','f6300000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status)
VALUES ('f6300000-0000-4000-8000-000000000024','f6300000-0000-4000-8000-000000000016','f6300000-0000-4000-8000-000000000014','f6300000-0000-4000-8000-000000000023','f6300000-0000-4000-8000-000000000001','draft');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000023","role":"authenticated"}';
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010',
 (SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at,'patch',jsonb_build_object('entered_value','2.3','canonical_value',2.3,'entered_unit','mg/L','canonical_unit','mg/L','is_below_mdl',false,'analysis_date',current_date))) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000024')),1,'Independent analyst saves measurement through authenticated RPC');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','f6300000-0000-4000-8000-000000000007',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at)) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000024')),1,'Independent analyst submits exact revision');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','pending_review','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at)) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000024')),1,'Analyst supervisor combination may review another analyst in assigned department');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6300000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6300000-0000-4000-8000-000000000010','reviewed','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at)) FROM public.results r WHERE r.id='f6300000-0000-4000-8000-000000000024')),1,'Supervisor QA combination may finally approve another supervisor review');
SELECT ok((SELECT status='approved' AND entered_by='f6300000-0000-4000-8000-000000000023' AND reviewed_by='f6300000-0000-4000-8000-000000000003' AND approved_by='f6300000-0000-4000-8000-000000000004' AND approved_at IS NOT NULL AND canonical_value=2.3 FROM public.results WHERE id='f6300000-0000-4000-8000-000000000024'),'Approved row preserves distinct analyst, reviewer and QA identities');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
