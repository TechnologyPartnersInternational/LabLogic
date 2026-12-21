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
SELECT throws_ok($q$INSERT INTO public.validation_errors(result_id,error_code,message,severity,organization_id,resolved)
 VALUES('f6000000-0000-4000-8000-000000000015','FORGED','Forged resolution','warning','f6000000-0000-4000-8000-000000000001',true)$q$,'42501',NULL,'Direct insert cannot forge acknowledgement');
SELECT throws_ok($q$SELECT * FROM public.read_recorded_validation_flags_for_actor(auth.uid(),public.get_my_org_id(),NULL)$q$,'42501',NULL,'Analyst cannot enter QA dashboard RPC');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT throws_ok($q$INSERT INTO public.validation_errors(result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000015','FOREIGN','Synthetic denied flag','warning','f6000000-0000-4000-8000-000000000021')$q$,'42501','Authorized laboratory result required for recorded flag','Other lab cannot attach flag to a known foreign result');
SELECT throws_ok($q$INSERT INTO public.validation_errors(result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000099','UNKNOWN','Synthetic denied flag','warning','f6000000-0000-4000-8000-000000000021')$q$,'42501','Authorized laboratory result required for recorded flag','Unknown and foreign result identifiers have identical denial');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT throws_ok($q$INSERT INTO public.validation_errors(result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000015','UNASSIGNED','Synthetic denied flag','warning','f6000000-0000-4000-8000-000000000001')$q$,'42501','Authorized laboratory result required for recorded flag','Unassigned analyst or supervisor cannot attach flags to another department');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$INSERT INTO public.validation_errors(result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000015','FORGEDLAB','Synthetic denied flag','warning','f6000000-0000-4000-8000-000000000021')$q$,'42501','Authorized laboratory result required for recorded flag','Assigned analyst cannot choose another laboratory');
SELECT ok((SELECT created_at > '2000-01-01'::timestamptz FROM public.validation_errors WHERE id='f6000000-0000-4000-8000-000000000016'),'Recorded flag timestamp is server assigned despite supplied historical timestamp');
SELECT is(jsonb_array_length(public.read_draft_submission_warnings_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',ARRAY['f6000000-0000-4000-8000-000000000015'::uuid])->'f6000000-0000-4000-8000-000000000015'),2,'Assigned analyst sees exact two open warnings');
SELECT throws_ok($q$UPDATE public.results SET status='pending_review' WHERE id='f6000000-0000-4000-8000-000000000015'$q$,'23514','Explain unresolved warnings before submitting','Direct API cannot bypass explanation');
SELECT throws_ok($q$SELECT public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'))))$q$,'23514','Explain unresolved warnings before submitting','Missing explanation refused atomically');
SELECT throws_ok($q$SELECT public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'warningExplanation',jsonb_build_object('reason','Confirmed independent bench check','sourceRevision',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'flagIds',jsonb_build_array('f6000000-0000-4000-8000-000000000016'),'advisories','[]'::jsonb))))$q$,'PT409','Draft warnings changed; refresh and explain the current selection','Omitted recorded warning refused');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'warningExplanation',jsonb_build_object('reason','Confirmed independent bench check','sourceRevision',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'flagIds',jsonb_build_array('f6000000-0000-4000-8000-000000000016','f6000000-0000-4000-8000-000000000018'),'advisories','[]'::jsonb)))),1,'Analyst submits exact revision with explanation');
SELECT is((SELECT submission_warning_explanation->>'reason' FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Confirmed independent bench check','Server retains analyst reason');
SELECT is((SELECT jsonb_array_length(submission_warning_explanation->'flags') FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),2,'Server retains both actual warning records');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Check confirmed by QA')$q$,'42501',NULL,'QA cannot acknowledge before independent supervisor review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review','approve',
 jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')))),1,'Supervisor independently reviews result');
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Check confirmed by QA')$q$,'42501',NULL,'Supervisor cannot acknowledge through QA dashboard');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id,resolved)
 VALUES('f6000000-0000-4000-8000-000000000017','f6000000-0000-4000-8000-000000000015','OLD','Historical resolution','warning','f6000000-0000-4000-8000-000000000001',true);
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.read_recorded_validation_flags_for_actor(auth.uid(),public.get_my_org_id(),NULL)),3::bigint,'Admin can read open and historical flags');
SELECT is((SELECT count(*) FROM public.read_recorded_validation_flags_for_actor(auth.uid(),public.get_my_org_id(),NULL) WHERE can_acknowledge),0::bigint,'Admin alone has no QA action');
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Check confirmed by QA')$q$,'42501',NULL,'Admin cannot acknowledge');
SELECT throws_ok($q$UPDATE public.validation_errors SET resolved=true WHERE id='f6000000-0000-4000-8000-000000000016'$q$,'42501',NULL,'Admin cannot rewrite flag');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.read_recorded_validation_flags_for_actor(auth.uid(),public.get_my_org_id(),NULL) WHERE can_acknowledge),2::bigint,'QA sees eligible open flags but not legacy resolution as actionable');
SELECT is((SELECT count(*) FROM public.read_recorded_validation_flags_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000016')),2::bigint,'Cursor retains remaining flags');
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),E'\t\n')$q$,'22023',NULL,'Blank reason refused');
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016','2000-01-01T00:00:00Z','Check confirmed by QA')$q$,'PT409',NULL,'Stale result revision refused');
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor('f6000000-0000-4000-8000-000000000004',public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'reason')$q$,'42501',NULL,'Stale actor refused');
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000017',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Check confirmed by QA')$q$,'PT409',NULL,'Legacy resolution not overwritten');
SELECT is(public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Check confirmed by QA'),'f6000000-0000-4000-8000-000000000016'::uuid,'QA acknowledges exact recorded flag');
SELECT ok((SELECT resolved AND reason='Check confirmed by QA' AND resolved_by=auth.uid() AND resolved_by_name='Synthetic QA Approver'
 AND resolved_at IS NOT NULL AND resolved_result_updated_at=result_updated_at AND NOT can_acknowledge FROM public.read_recorded_validation_flags_for_actor(auth.uid(),public.get_my_org_id(),NULL) WHERE id='f6000000-0000-4000-8000-000000000016'),'Named actor, reason, date and exact revision retained');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'reviewed','Acknowledgement does not approve or edit result');
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Check confirmed by QA')$q$,'PT409',NULL,'Repeat acknowledgement denied');
SELECT ok(EXISTS(SELECT 1 FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010',ARRAY['f6000000-0000-4000-8000-000000000015'::uuid]) e
 CROSS JOIN LATERAL jsonb_array_elements(e.flags) AS item(entry)
 WHERE item.entry->>'id'='f6000000-0000-4000-8000-000000000016' AND item.entry->>'resolved_by_name'='Synthetic QA Approver'
 AND item.entry->>'reason'='Check confirmed by QA'),'Reviewer receives stored acknowledgement evidence');
SELECT ok(EXISTS(SELECT 1 FROM public.audit_logs a WHERE a.entity_type='validation_errors' AND a.entity_id='f6000000-0000-4000-8000-000000000016'
 AND a.user_id=auth.uid() AND a.action='update' AND a.new_value->>'override_reason'='Check confirmed by QA'),'Acknowledgement audited');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT ok(EXISTS(SELECT 1 FROM public.review_result_evidence_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010',ARRAY['f6000000-0000-4000-8000-000000000015'::uuid]) e
 CROSS JOIN LATERAL jsonb_array_elements(e.flags) AS item(entry)
 WHERE item.entry->>'id'='f6000000-0000-4000-8000-000000000016' AND item.entry->>'resolved_by_name'='Synthetic QA Approver'),'Assigned supervisor sees QA evidence without approver privileges');
-- A second independently reviewed result has no recorded warnings. The
-- mixed approval must roll back BOTH rows and their snapshots on a late flag.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f6000000-0000-4000-8000-000000000024','f6000000-0000-4000-8000-000000000010','WF-S2','water',current_date,'f6000000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,entered_value,canonical_value,entered_unit,canonical_unit)
 VALUES('f6000000-0000-4000-8000-000000000025','f6000000-0000-4000-8000-000000000024','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','2.4',2.4,'mg/L','mg/L');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000007',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000025','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000025')))),1,'Second clean result submitted');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','pending_review','approve',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000025','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000025')))),1,'Second clean result independently reviewed');
-- #34: late warning was not in the analyst's immutable submission explanation.
-- The independent supervisor may record it, but final QA may not skip disposition.
INSERT INTO public.validation_errors(id,result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000019','f6000000-0000-4000-8000-000000000015','LATE','Late recorded warning','warning','f6000000-0000-4000-8000-000000000001');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$UPDATE public.results SET status='approved' WHERE id='f6000000-0000-4000-8000-000000000015'$q$,'23514','Unexplained recorded warnings require QA disposition before approval','Direct API refuses final approval with unexplained late warning');
SELECT throws_ok($q$SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed','approve',
 jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'))))$q$,'23514','Unexplained recorded warnings require QA disposition before approval','Batch approval also refuses unexplained late warning');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'reviewed','Blocked approval retains reviewed status');
SELECT throws_ok($q$SELECT public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed','approve',(SELECT jsonb_agg(jsonb_build_object('id',id,'expectedUpdatedAt',updated_at) ORDER BY id) FROM public.results WHERE id IN ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000025')))$q$,'23514','Unexplained recorded warnings require QA disposition before approval','Mixed batch approval refuses one unexplained warning atomically');
SELECT is((SELECT count(*) FROM public.results WHERE id IN ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000025') AND status='reviewed'),2::bigint,'Both reviewed rows survive failed mixed approval');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id IN ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000025')),0::bigint,'No approval snapshots survive refused mixed approval');

SELECT is(public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000019',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Independent QA checked the late warning'),'f6000000-0000-4000-8000-000000000019'::uuid,'QA disposition recorded before approval');
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','reviewed','approve',
 (SELECT jsonb_agg(jsonb_build_object('id',id,'expectedUpdatedAt',updated_at) ORDER BY id) FROM public.results WHERE id IN ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000025'))),2,'Both independently reviewed results approved after warning disposition');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id IN ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000025')),2::bigint,'Successful mixed approval preserves both snapshots');
SELECT is((SELECT count(*) FROM public.read_recorded_validation_flags_for_actor(auth.uid(),public.get_my_org_id(),NULL) WHERE can_acknowledge),0::bigint,'Approved result not actionable');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.release_project('f6000000-0000-4000-8000-000000000010')$q$,'Existing release remains separate from advisory acknowledgement policy');
SELECT throws_ok($q$INSERT INTO public.validation_errors(result_id,error_code,message,severity,organization_id)
 VALUES('f6000000-0000-4000-8000-000000000015','AFTERRELEASE','Synthetic denied flag','warning','f6000000-0000-4000-8000-000000000001')$q$,'42501','Authorized laboratory result required for recorded flag','Admin cannot add a flag after release');
SELECT is((SELECT count(*) FROM public.validation_errors),4::bigint,'Denied flag attempts did not create retained records');
-- The actual retained warning and accountable audit event must be exported in
-- all applicable formats, not just shown in the live review dashboard.
SELECT is(jsonb_array_length(public.export_released_project_records('f6000000-0000-4000-8000-000000000010')::jsonb->'validation_errors'),4,'Released project archive retains open, legacy and acknowledged flags');
SELECT ok(EXISTS(SELECT 1 FROM jsonb_array_elements(public.export_released_project_records('f6000000-0000-4000-8000-000000000010')::jsonb->'validation_errors') v
 WHERE v->>'id'='f6000000-0000-4000-8000-000000000016' AND v->>'override_reason'='Check confirmed by QA'
 AND v->>'resolved_by_name'='Synthetic QA Approver' AND v->>'resolved_result_updated_at' IS NOT NULL),'Released archive retains accountable exact-revision resolution');
SELECT ok(EXISTS(SELECT 1 FROM jsonb_array_elements(public.export_released_project_records('f6000000-0000-4000-8000-000000000010')::jsonb->'audit_events') a
 WHERE a->>'entity_type'='validation_errors' AND a->>'entity_id'='f6000000-0000-4000-8000-000000000016'
 AND a->>'user_id'='f6000000-0000-4000-8000-000000000005' AND a->'new_value'->>'override_reason'='Check confirmed by QA'),'Released archive contains actual QA audit event');
SELECT ok(EXISTS(SELECT 1 FROM jsonb_array_elements(public.export_laboratory_records()::jsonb->'audit_events') a
 WHERE a->>'entity_type'='validation_errors' AND a->>'entity_id'='f6000000-0000-4000-8000-000000000016'
 AND a->>'user_id'='f6000000-0000-4000-8000-000000000005' AND a->'new_value'->>'override_reason'='Check confirmed by QA'),'Laboratory archive contains actual QA audit event');
SELECT ok(EXISTS(SELECT 1 FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'audit_events',NULL,200)::jsonb->'records') a
 WHERE a->'record'->>'entity_type'='validation_errors' AND a->'record'->>'entity_id'='f6000000-0000-4000-8000-000000000016'
 AND a->'record'->>'user_id'='f6000000-0000-4000-8000-000000000005'
 AND a->'record'->'new_value'->>'override_reason'='Check confirmed by QA'),'Paged archive contains actual QA audit event');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000018',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Check confirmed by QA')$q$,'42501',NULL,'Released project flag cannot be changed');
SELECT throws_ok($q$SELECT public.export_released_project_records('f6000000-0000-4000-8000-000000000010')$q$,'42501',NULL,'QA-only cannot export confidential released archive');
SELECT throws_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'audit_events',NULL,200)$q$,'42501',NULL,'QA-only cannot export confidential audit collection');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.read_recorded_validation_flags_for_actor(auth.uid(),public.get_my_org_id(),NULL)),0::bigint,'Other lab cannot read flags');
SELECT throws_ok($q$SELECT public.export_released_project_records('f6000000-0000-4000-8000-000000000010')$q$,'42501',NULL,'Other laboratory admin cannot export project flags or audit');
SELECT ok(NOT EXISTS(SELECT 1 FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'audit_events',NULL,200)::jsonb->'records') a
 WHERE a->'record'->>'entity_type'='validation_errors' OR a->'record'->>'organization_id' IS DISTINCT FROM public.get_my_org_id()::text),'Other laboratory archive does not disclose validation audit or foreign rows');
SELECT throws_ok($q$SELECT public.acknowledge_recorded_validation_flag_for_actor(auth.uid(),public.get_my_org_id(),'f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000016',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Check confirmed by QA')$q$,'42501',NULL,'Other lab cannot acknowledge');
SELECT ok(NOT has_function_privilege('anon','public.acknowledge_recorded_validation_flag_for_actor(uuid,uuid,uuid,uuid,timestamptz,text)','EXECUTE'),'Anonymous acknowledgement denied');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
