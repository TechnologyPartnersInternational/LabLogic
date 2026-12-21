BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES ('f3800000-0000-4000-8000-000000000002','admin@release.test'),('f3800000-0000-4000-8000-000000000003','analyst@release.test'),('f3800000-0000-4000-8000-000000000004','supervisor@release.test'),('f3800000-0000-4000-8000-000000000005','qa@release.test'),('f3800000-0000-4000-8000-000000000006','other@release.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3800000-0000-4000-8000-000000000001','Workflow Lab','release-test-lab');
UPDATE public.profiles SET organization_id='f3800000-0000-4000-8000-000000000001' WHERE id IN ('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000003','f3800000-0000-4000-8000-000000000004','f3800000-0000-4000-8000-000000000005','f3800000-0000-4000-8000-000000000006');
UPDATE public.profiles SET full_name=CASE id WHEN 'f3800000-0000-4000-8000-000000000002'::uuid THEN 'Synthetic Release Officer' WHEN 'f3800000-0000-4000-8000-000000000005'::uuid THEN 'Synthetic QA' ELSE 'Synthetic staff' END
 WHERE organization_id='f3800000-0000-4000-8000-000000000001';
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f3800000-0000-4000-8000-000000000007','Custom A','custom-a','f3800000-0000-4000-8000-000000000001'),('f3800000-0000-4000-8000-000000000008','Custom B','custom-b','f3800000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f3800000-0000-4000-8000-000000000002','admin',NULL,'f3800000-0000-4000-8000-000000000001'),
 ('f3800000-0000-4000-8000-000000000003','wet_chemistry_analyst','f3800000-0000-4000-8000-000000000007','f3800000-0000-4000-8000-000000000001'),
 ('f3800000-0000-4000-8000-000000000003','lab_supervisor','f3800000-0000-4000-8000-000000000007','f3800000-0000-4000-8000-000000000001'),
 ('f3800000-0000-4000-8000-000000000004','lab_supervisor','f3800000-0000-4000-8000-000000000007','f3800000-0000-4000-8000-000000000001'),
 ('f3800000-0000-4000-8000-000000000004','qa_officer',NULL,'f3800000-0000-4000-8000-000000000001'),
 ('f3800000-0000-4000-8000-000000000005','qa_officer',NULL,'f3800000-0000-4000-8000-000000000001'),
 ('f3800000-0000-4000-8000-000000000006','wet_chemistry_analyst','f3800000-0000-4000-8000-000000000008','f3800000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3800000-0000-4000-8000-000000000009','Client','f3800000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f3800000-0000-4000-8000-000000000010','WF-1','Workflow','f3800000-0000-4000-8000-000000000009','f3800000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f3800000-0000-4000-8000-000000000011','f3800000-0000-4000-8000-000000000010','WF-S1','water',current_date,'f3800000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f3800000-0000-4000-8000-000000000012','WF-M','Method','EPA','f3800000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES ('f3800000-0000-4000-8000-000000000013','Workflow parameter','WF-P','wet_chemistry','Physico-Chemical','f3800000-0000-4000-8000-000000000007','f3800000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,organization_id) VALUES ('f3800000-0000-4000-8000-000000000014','f3800000-0000-4000-8000-000000000013','water','f3800000-0000-4000-8000-000000000012','mg/L',0.1,0.5,'f3800000-0000-4000-8000-000000000001');
-- A valid independently approved result. Additional incomplete fixtures are
-- created and removed in the privileged local seed session only.
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,reviewed_by,reviewed_at,approved_by,approved_at,entered_value,canonical_value,organization_id,status)
 VALUES ('f3800000-0000-4000-8000-000000000015','f3800000-0000-4000-8000-000000000011','f3800000-0000-4000-8000-000000000014','f3800000-0000-4000-8000-000000000003','f3800000-0000-4000-8000-000000000004',now(),'f3800000-0000-4000-8000-000000000005',now(),'0',0,'f3800000-0000-4000-8000-000000000001','approved');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id)
 VALUES ('f3800000-0000-4000-8000-000000000016','f3800000-0000-4000-8000-000000000010','NO-TESTS','water',current_date,'f3800000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id)
 VALUES ('f3800000-0000-4000-8000-000000000017','EMPTY','Empty project','f3800000-0000-4000-8000-000000000009','f3800000-0000-4000-8000-000000000001');
INSERT INTO auth.users(id,email) VALUES ('f3800000-0000-4000-8000-000000000022','external@release.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f3800000-0000-4000-8000-000000000021','External Lab','release-external');
UPDATE public.profiles SET organization_id='f3800000-0000-4000-8000-000000000021' WHERE id='f3800000-0000-4000-8000-000000000022';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f3800000-0000-4000-8000-000000000022','admin','f3800000-0000-4000-8000-000000000021');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f3800000-0000-4000-8000-000000000023','External client','f3800000-0000-4000-8000-000000000021');
SELECT ok(NOT has_function_privilege('anon','public.export_laboratory_records()','EXECUTE'),'Anonymous laboratory archive prohibited');
SELECT ok(NOT has_function_privilege('service_role','public.export_laboratory_records()','EXECUTE'),'Unaudited service role laboratory archive prohibited');
SELECT ok(NOT has_function_privilege('anon','public.release_project(uuid,text)','EXECUTE'),'Anonymous release not permitted');
SELECT ok(NOT has_function_privilege('anon','public.export_released_project_records(uuid)','EXECUTE'),'Anonymous archive export not permitted');
SELECT ok(NOT has_function_privilege('service_role','public.export_released_project_records(uuid)','EXECUTE'),'Unaudited service role archive export not permitted');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.export_released_project_records('f3800000-0000-4000-8000-000000000010')$$,'42501',NULL,'Unreleased project cannot be archived');
SELECT throws_ok($$UPDATE public.projects SET status='completed' WHERE id='f3800000-0000-4000-8000-000000000010'$$,'42501',NULL,'Direct completion prohibited');
SELECT throws_ok($$UPDATE public.projects SET results_issued_date=current_date WHERE id='f3800000-0000-4000-8000-000000000010'$$,'42501',NULL,'Direct issue date prohibited');
SELECT throws_ok($$UPDATE public.projects SET released_by='f3800000-0000-4000-8000-000000000005' WHERE id='f3800000-0000-4000-8000-000000000010'$$,'42501',NULL,'Release actor cannot be forged');
SELECT throws_ok($$UPDATE public.samples SET status='released' WHERE id='f3800000-0000-4000-8000-000000000011'$$,'42501',NULL,'Direct sample release prohibited');
SELECT throws_ok($$SELECT public.release_project('f3800000-0000-4000-8000-000000000017')$$,'23514',NULL,'Empty project blocked');
SELECT throws_ok($$SELECT public.release_project('f3800000-0000-4000-8000-000000000010')$$,'23514',NULL,'Sample without tests blocks release');
SELECT is((SELECT status FROM public.samples WHERE id='f3800000-0000-4000-8000-000000000011'),'received'::public.sample_status,'Failed release leaves sample unchanged');
SELECT is((SELECT status FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'),'active','Failed release leaves project unchanged');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT throws_ok($$SELECT public.release_project('f3800000-0000-4000-8000-000000000010')$$,'42501',NULL,'Other laboratory admin cannot release');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($$SELECT public.release_project('f3800000-0000-4000-8000-000000000010')$$,'42501',NULL,'QA-only role cannot release');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
-- Add a draft, then a legacy blank approved row to the otherwise empty sample.
INSERT INTO public.results(sample_id,parameter_config_id,organization_id,status) VALUES ('f3800000-0000-4000-8000-000000000016','f3800000-0000-4000-8000-000000000014','f3800000-0000-4000-8000-000000000001','draft');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.release_project('f3800000-0000-4000-8000-000000000010')$$,'23514',NULL,'Draft blocks project release');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.results SET status='approved',entered_value=' ',entered_by='f3800000-0000-4000-8000-000000000003',reviewed_by='f3800000-0000-4000-8000-000000000004',reviewed_at=now(),approved_by='f3800000-0000-4000-8000-000000000005',approved_at=now() WHERE sample_id='f3800000-0000-4000-8000-000000000016';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.release_project('f3800000-0000-4000-8000-000000000010')$$,'23514',NULL,'Legacy approved blank blocks release');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.results SET entered_value='1',reviewed_by='f3800000-0000-4000-8000-000000000003' WHERE sample_id='f3800000-0000-4000-8000-000000000016';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.release_project('f3800000-0000-4000-8000-000000000010')$$,'23514',NULL,'Legacy self-review blocks release');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.results SET reviewed_by='f3800000-0000-4000-8000-000000000004' WHERE sample_id='f3800000-0000-4000-8000-000000000016';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
-- An offline legacy mismatch is preserved, not silently repaired.
UPDATE public.samples SET matrix='sediment' WHERE id='f3800000-0000-4000-8000-000000000016';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($m$SELECT public.release_project('f3800000-0000-4000-8000-000000000010')$m$,'23514',NULL,'Legacy approved wrong-matrix result blocks release');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.samples SET matrix='water' WHERE id='f3800000-0000-4000-8000-000000000016';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT ok(NOT has_function_privilege('anon','public.release_project_for_actor(uuid,uuid,uuid,text)','EXECUTE'),'Anonymous bound release denied');
SELECT ok(NOT has_function_privilege('service_role','public.release_project_for_actor(uuid,uuid,uuid,text)','EXECUTE'),'Service bound release denied');
SELECT throws_ok($q$SELECT public.release_project_for_actor('f3800000-0000-4000-8000-000000000004',public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010')$q$,'42501',NULL,'Changed same-lab actor cannot replay confirmation');
SELECT throws_ok($q$SELECT public.release_project_for_actor(auth.uid(),'f3800000-0000-4000-8000-000000000021','f3800000-0000-4000-8000-000000000010')$q$,'42501',NULL,'Changed laboratory cannot replay confirmation');
SELECT is((SELECT status FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'),'active','Refused confirmations leave project active');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.release_project_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010')$q$,'42501',NULL,'Bound RPC does not elevate QA-only actor');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
-- Both legacy approvals lack a real approval snapshot. Do not release them
-- merely because their status and separation-of-duties fields look complete.
SELECT is((public.get_project_release_readiness_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010')->>'is_ready_for_release'),'false','Legacy approvals without snapshots are not release-ready');
SELECT throws_ok($q$SELECT public.release_project_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010','Unverified legacy approval')$q$,'23514',NULL,'Legacy approval evidence missing: release refused');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE organization_id=public.get_my_org_id()),0::bigint,'No historical approval snapshot is fabricated');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT lives_ok($q$SELECT public.reopen_approval_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010',r.id,r.updated_at,r.approved_at,'Legacy evidence requires new independent approval') FROM public.results r WHERE r.sample_id='f3800000-0000-4000-8000-000000000011'$q$,'QA reopens first legacy result');
SELECT lives_ok($q$SELECT public.reopen_approval_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010',r.id,r.updated_at,r.approved_at,'Legacy evidence requires new independent approval') FROM public.results r WHERE r.sample_id='f3800000-0000-4000-8000-000000000016'$q$,'QA reopens second legacy result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.save_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010',
 (SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at,'patch',jsonb_build_object('entered_value','1.2','canonical_value',1.2,'draft_edit_reason','Synthetic legacy measurement reconfirmation','entered_unit','mg/L','canonical_unit','mg/L','is_below_mdl',false,'analysis_date',CASE WHEN s.sample_id='WF-S1' THEN current_date ELSE NULL END,'batch_id',CASE WHEN s.sample_id='WF-S1' THEN 'B-RELEASE-1' ELSE 'B-RELEASE-2' END,'instrument_id',CASE WHEN s.sample_id='WF-S1' THEN 'I-RELEASE-1' ELSE NULL END)) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3800000-0000-4000-8000-000000000010')),2,'Analyst confirms both synthetic measurements');
SELECT is(public.submit_draft_results_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010','f3800000-0000-4000-8000-000000000007',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3800000-0000-4000-8000-000000000010')),2,'Submit recovered drafts');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010','pending_review','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3800000-0000-4000-8000-000000000010')),2,'Independent supervisor review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is(public.transition_review_results_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010','reviewed','approve',(SELECT jsonb_agg(jsonb_build_object('id',r.id,'expectedUpdatedAt',r.updated_at) ORDER BY r.id) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id='f3800000-0000-4000-8000-000000000010')),2,'Independent QA creates new approval evidence');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE organization_id=public.get_my_org_id()),2::bigint,'Only real reapprovals created snapshots');

-- Both rows of a single approval statement retain the complete original
-- metadata and analytical evidence; counts alone cannot detect mispairing.
SELECT is((SELECT count(*) FROM public.result_approval_snapshots ap
 JOIN public.results n ON n.id=ap.result_id
 JOIN public.parameter_configs c ON c.id=n.parameter_config_id
 JOIN public.parameters p ON p.id=c.parameter_id
 JOIN public.methods m ON m.id=c.method_id
 WHERE ap.organization_id=public.get_my_org_id()
   AND ap.sample_id=n.sample_id AND ap.approved_at=n.approved_at
   AND ap.approved_by=auth.uid() AND ap.approved_by=n.approved_by
   AND ap.approver_name='Synthetic QA'
   AND ap.metadata=jsonb_build_object(
    'parameter_config_id', c.id, 'parameter_id', p.id, 'method_id', m.id,
    'config_updated_at', c.updated_at, 'matrix', c.matrix,
    'canonical_unit', c.canonical_unit, 'mdl', c.mdl, 'loq', c.loq,
    'decimal_places', c.decimal_places, 'report_below_mdl_as', c.report_below_mdl_as,
    'parameter_name', p.name, 'parameter_abbr', p.abbreviation,
    'lab_section', p.lab_section, 'analyte_group', p.analyte_group,
    'method_code', m.code, 'method_name', m.name
  )
   AND ap.analytical_value=jsonb_build_object(
      'entered_value', n.entered_value, 'entered_unit', n.entered_unit,
      'canonical_value', n.canonical_value, 'canonical_unit', n.canonical_unit,
      'is_below_mdl', n.is_below_mdl, 'qualifier', n.qualifier,
      'is_calculated', n.is_calculated, 'calculation_provenance_id', n.calculation_provenance_id, 'entered_by', n.entered_by,
      'entered_at', n.entered_at, 'analysis_date', n.analysis_date,
       'batch_id', n.batch_id, 'instrument_id', n.instrument_id,
       'draft_edit_reason', n.draft_edit_reason, 'draft_edit_number', n.draft_edit_number,
       'draft_handover_history', n.draft_handover_history, 'submission_warning_explanation', n.submission_warning_explanation,
       'reviewed_by', n.reviewed_by,
      'reviewed_at', n.reviewed_at, 'revision_number', n.revision_number
    )),2::bigint,
 'Batch snapshots preserve exact per-result analytical and catalogue evidence');
SELECT ok(NOT has_function_privilege('authenticated','public.capture_result_approval_snapshot()','EXECUTE'),
 'Authenticated callers cannot invoke the batch snapshot trigger');
SELECT ok(NOT has_function_privilege('service_role','public.capture_result_approval_snapshot()','EXECUTE'),
 'Service API cannot invoke the batch snapshot trigger');

SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is((public.get_project_release_readiness_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010')->>'is_ready_for_release'),'true','Reapproved results have release evidence');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
-- Rollback-only corruption fixture: mimic an inconsistent pre-existing record.
-- No client or production data is touched; ordinary users cannot perform this write.
UPDATE public.results SET entered_value='1.6',canonical_value=1.6 WHERE id='f3800000-0000-4000-8000-000000000015';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is((public.get_project_release_readiness_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010')->>'is_ready_for_release'),'false','Changed analytical evidence invalidates readiness');
SELECT throws_ok($q$SELECT public.release_project_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010','Stale snapshot')$q$,'23514',NULL,'Stale snapshot blocks irreversible release');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.results SET entered_value='1.2',canonical_value=1.2 WHERE id='f3800000-0000-4000-8000-000000000015';
UPDATE public.profiles SET full_name='' WHERE id='f3800000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.release_project_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010','Unnamed release')$q$,'23514','A named release officer is required before release','Unnamed release officer refused');
SELECT is((SELECT status FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'),'active','All refused releases leave project active');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.profiles SET full_name='Synthetic Release Officer' WHERE id='f3800000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
-- PRJ-02: an otherwise releasable project must not be issued before its recorded
-- analysis end date. The failed release must roll back both parent and children.
SELECT lives_ok($q$UPDATE public.projects SET analysis_end_date=(clock_timestamp() AT TIME ZONE 'Africa/Lagos')::date+2
 WHERE id='f3800000-0000-4000-8000-000000000010'$q$,'Future planned analysis end can be recorded before release');
SELECT is((public.get_project_release_readiness_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010')->>'chronology_valid'),'false','Future analysis end prevents chronological readiness');
SELECT is((public.get_project_release_readiness_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010')->>'is_ready_for_release'),'false','Release register does not advertise premature readiness');
SELECT throws_ok($q$SELECT public.release_project_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010','Premature issue')$q$,'23514',NULL,'Release before recorded analysis end refused');
SELECT ok((SELECT status='active' AND results_issued_date IS NULL AND released_at IS NULL AND released_by IS NULL
 FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'),'Premature issue leaves project and release provenance unchanged');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f3800000-0000-4000-8000-000000000010' AND status='released'),0::bigint,'Premature issue leaves every sample unreleased');
SELECT lives_ok($q$UPDATE public.projects SET analysis_end_date=NULL WHERE id='f3800000-0000-4000-8000-000000000010'$q$,'Restore originally unrecorded analysis end in synthetic fixture');
SELECT is((public.get_project_release_readiness_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010')->>'chronology_valid'),'true','Chronological readiness restored');
SELECT lives_ok($q$SELECT public.release_project_for_actor(auth.uid(),public.get_my_org_id(),'f3800000-0000-4000-8000-000000000010','Synthetic release note')$q$,'Authorized bound release of complete project');
SELECT is((SELECT status FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'),'completed','Project completed');
SELECT is((SELECT count(*) FROM public.samples WHERE project_id='f3800000-0000-4000-8000-000000000010' AND status='released'),2::bigint,'All samples released together');
SELECT is((SELECT released_by FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'),'f3800000-0000-4000-8000-000000000002'::uuid,'Release actor stamped by database');
SELECT is((SELECT release_notes FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'),'Synthetic release note','Release notes persisted');
SELECT ok((SELECT released_at IS NOT NULL AND results_issued_date=(released_at AT TIME ZONE 'Africa/Lagos')::date FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'),'Issue date uses Nigerian local date');
SELECT throws_ok($$SELECT public.release_project('f3800000-0000-4000-8000-000000000010')$$,'23514',NULL,'Second release rejected');
SELECT throws_ok($$UPDATE public.projects SET release_notes='tampered' WHERE id='f3800000-0000-4000-8000-000000000010'$$,'42501',NULL,'Release record immutable');
SELECT throws_ok($$INSERT INTO public.samples(project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f3800000-0000-4000-8000-000000000010','LATE','water',current_date,'f3800000-0000-4000-8000-000000000001')$$,'42501',NULL,'Cannot add sample after release');
SELECT throws_ok($$UPDATE public.samples SET location='changed' WHERE id='f3800000-0000-4000-8000-000000000011'$$,'42501',NULL,'Released sample cannot be edited');
SELECT throws_ok($$DELETE FROM public.projects WHERE id='f3800000-0000-4000-8000-000000000010'$$,'42501',NULL,'Released project cannot be deleted');
SELECT ok(EXISTS (SELECT 1 FROM public.audit_logs WHERE entity_type='projects' AND entity_id='f3800000-0000-4000-8000-000000000010' AND action='update' AND user_id='f3800000-0000-4000-8000-000000000002' AND new_value->>'release_notes'='Synthetic release note'),'Release captured in audit trail');
SELECT is((public.export_released_project_records('f3800000-0000-4000-8000-000000000010')::jsonb->'project'->>'id'),'f3800000-0000-4000-8000-000000000010','Archive retains released project identity');
SELECT is(jsonb_array_length(public.export_released_project_records('f3800000-0000-4000-8000-000000000010')::jsonb->'samples'),2,'Archive includes all project samples');
SELECT is(jsonb_array_length(public.export_released_project_records('f3800000-0000-4000-8000-000000000010')::jsonb->'results'),2,'Archive includes both approved results');
SELECT is(jsonb_array_length(public.export_released_project_records('f3800000-0000-4000-8000-000000000010')::jsonb->'approval_snapshots'),2,'Archive retains only the two real reapproval snapshots');
SELECT ok(jsonb_array_length(public.export_released_project_records('f3800000-0000-4000-8000-000000000010')::jsonb->'audit_events')>0,'Archive includes retained audit events');
SELECT is((public.export_released_project_records('f3800000-0000-4000-8000-000000000010')::jsonb->>'organization_id'),'f3800000-0000-4000-8000-000000000001','Archive belongs to requesting laboratory');
SELECT is((public.export_released_project_records('f3800000-0000-4000-8000-000000000010')::jsonb->'coverage'->>'full_laboratory_backup'),'false','Archive explicitly not a full backup');
SELECT is(public.export_laboratory_records()::jsonb->>'organization_id','f3800000-0000-4000-8000-000000000001','Laboratory archive tenant identity');
SELECT is(jsonb_array_length(public.export_laboratory_records()::jsonb->'projects'),2,'Laboratory archive includes active and released projects');
SELECT is(jsonb_array_length(public.export_laboratory_records()::jsonb->'clients'),1,'Laboratory archive excludes external client');
SELECT is(jsonb_array_length(public.export_laboratory_records()::jsonb->'results'),2,'Laboratory archive includes analytical results');
SELECT ok(NOT (public.export_laboratory_records()::jsonb ? 'pending_invitations'),'Invitation tokens omitted');
SELECT ok(NOT (public.export_laboratory_records()::jsonb ? 'notifications'),'Notifications omitted');
SELECT is(public.export_laboratory_records()::jsonb->'coverage'->>'full_database_backup','false','Operational archive is not a database backup');
SELECT ok(NOT has_function_privilege('anon','public.export_laboratory_archive_page(uuid,uuid,text,text,integer)','EXECUTE'),'Anon page denied');
SELECT ok(NOT has_function_privilege('service_role','public.export_laboratory_archive_page(uuid,uuid,text,text,integer)','EXECUTE'),'Service role page denied');
SELECT is((public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',NULL,1)::jsonb->>'total_count')::integer,2,'Count includes all lab projects');
SELECT is(jsonb_array_length(public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',NULL,1)::jsonb->'records'),1,'Page limited');
SELECT is(public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',NULL,1)::jsonb->>'has_more','true','First page has continuation');
SELECT is(public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',(public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',NULL,1)::jsonb->>'next_cursor'),1)::jsonb->>'has_more','false','Second page ends collection');
SELECT is(public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',(public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',NULL,1)::jsonb->>'next_cursor'),1)::jsonb->'records'->0->'record'->>'id','f3800000-0000-4000-8000-000000000017','Second page next project');
SELECT is((public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','clients',NULL,1)::jsonb->>'total_count')::integer,1,'External clients excluded');
SELECT ok(NOT (public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','profiles',NULL,1)::jsonb->'records'->0->'record' ? 'avatar_url'),'Profile projection explicit');
SELECT is(public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','organizations',NULL,1)::jsonb->'records'->0->'record'->>'id','f3800000-0000-4000-8000-000000000001','Organization scoped');
SELECT throws_ok($q$SELECT public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','pending_invitations',NULL,1)$q$,'22023',NULL,'Invitation export refused');
SELECT throws_ok($q$SELECT public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',NULL,201)$q$,'22023',NULL,'Invalid page limit');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'organizations',NULL,1)$q$,'Page query for organizations');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'clients',NULL,1)$q$,'Page query for clients');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'projects',NULL,1)$q$,'Page query for projects');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'samples',NULL,1)$q$,'Page query for samples');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'results',NULL,1)$q$,'Page query for results');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'departments',NULL,1)$q$,'Page query for departments');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'parameters',NULL,1)$q$,'Page query for parameters');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'parameter_configs',NULL,1)$q$,'Page query for parameter_configs');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'methods',NULL,1)$q$,'Page query for methods');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'test_packages',NULL,1)$q$,'Page query for test_packages');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'test_package_parameters',NULL,1)$q$,'Page query for test_package_parameters');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'calculation_rule_configs',NULL,1)$q$,'Page query for calculation_rule_configs');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'validation_rule_configs',NULL,1)$q$,'Page query for validation_rule_configs');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'validation_errors',NULL,1)$q$,'Page query for validation_errors');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'compliance_documents',NULL,1)$q$,'Page query for compliance_documents');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'user_roles',NULL,1)$q$,'Page query for user_roles');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'result_calculation_provenance',NULL,1)$q$,'Page query for result_calculation_provenance');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'profiles',NULL,1)$q$,'Page query for profiles');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_settings',NULL,1)$q$,'Page query for lab_settings');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'approval_snapshots',NULL,1)$q$,'Page query for approval_snapshots');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'audit_events',NULL,1)$q$,'Page query for audit_events');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'issued_certificates',NULL,1)$q$,'Page query for issued_certificates');
SELECT lives_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'certificate_amendments',NULL,1)$q$,'Page query for certificate_amendments');

SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.export_released_project_records('f3800000-0000-4000-8000-000000000010')$q$,'42501',NULL,'Other laboratory admin cannot archive');
SELECT throws_ok($q$SELECT public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000002','f3800000-0000-4000-8000-000000000001','projects',NULL,1)$q$,'42501',NULL,'External admin cannot reuse first lab scope');
SELECT is(jsonb_array_length(public.export_laboratory_records()::jsonb->'projects'),0,'Other laboratory archive excludes first laboratory projects');
SELECT is(jsonb_array_length(public.export_laboratory_records()::jsonb->'clients'),1,'Other laboratory sees its own client only');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.export_released_project_records('f3800000-0000-4000-8000-000000000010')$q$,'42501',NULL,'QA-only role cannot export raw archive');
SELECT throws_ok($q$SELECT public.export_laboratory_records()$q$,'42501',NULL,'QA-only role cannot export laboratory archive');
SELECT throws_ok($q$SELECT public.export_laboratory_archive_page('f3800000-0000-4000-8000-000000000005','f3800000-0000-4000-8000-000000000001','projects',NULL,1)$q$,'42501',NULL,'QA-only cannot export pages');
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($q$SELECT public.export_released_project_records('f3800000-0000-4000-8000-000000000010')$q$,'42501',NULL,'Non-admin cannot export raw archive');
SELECT throws_ok($q$SELECT public.export_laboratory_records()$q$,'42501',NULL,'Analyst cannot export laboratory archive');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
-- Populate only this rollback-only fixture. A collection larger than the
-- REST row limit must traverse every key without duplicates or omissions.
INSERT INTO public.clients(name,organization_id)
SELECT 'Synthetic archive client '||g,'f3800000-0000-4000-8000-000000000001'::uuid
FROM generate_series(1,1001) g;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f3800000-0000-4000-8000-000000000002","role":"authenticated"}';
WITH RECURSIVE pages(step,p) AS (
 SELECT 1,public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'clients',NULL,200)::jsonb
 UNION ALL
 SELECT step+1,public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'clients',p->>'next_cursor',200)::jsonb
 FROM pages WHERE p->>'has_more'='true' AND step<7
), records AS (
 SELECT r.v FROM pages CROSS JOIN LATERAL jsonb_array_elements(p->'records') r(v)
)
SELECT is(
 jsonb_build_object('rows',(SELECT count(*) FROM records),
 'distinct',(SELECT count(DISTINCT v->>'key') FROM records),
 'tenant',(SELECT bool_and(v->'record'->>'organization_id'='f3800000-0000-4000-8000-000000000001') FROM records),
 'pages',(SELECT count(*) FROM pages),'last_has_more',(SELECT p->'has_more' FROM pages ORDER BY step DESC LIMIT 1)),
 '{"rows":1002,"distinct":1002,"tenant":true,"pages":6,"last_has_more":false}'::jsonb,
 'Large collection traverses 1002 tenant rows over six bounded pages');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
