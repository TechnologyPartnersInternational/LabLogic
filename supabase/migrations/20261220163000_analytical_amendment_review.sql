-- #15: candidate-level submission and independent technical / QA authorization.
-- Immutable decisions are bound to the actual candidate and contemporaneous
-- scientific context. A change in either invalidates the current decision.
CREATE TABLE public.analytical_amendment_events (
 request_id uuid NOT NULL,
 result_id uuid NOT NULL,
 revision integer NOT NULL,
 event_no integer NOT NULL CHECK(event_no>0),
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 action text NOT NULL CHECK(action IN ('submitted','reviewed','returned_to_analyst','returned_to_supervisor','approved')),
 evidence_token text NOT NULL CHECK(evidence_token ~ '^[a-f0-9]{64}$'),
 evidence jsonb NOT NULL CHECK(jsonb_typeof(evidence)='object'),
 actor_id uuid NOT NULL,
 actor_name text NOT NULL CHECK(length(btrim(actor_name))>0),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 2000),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(request_id,result_id,revision,event_no),
 FOREIGN KEY(request_id,result_id,revision) REFERENCES public.analytical_amendment_candidates(request_id,result_id,revision) ON DELETE RESTRICT
);
ALTER TABLE public.analytical_amendment_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.analytical_amendment_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_analytical_amendment_event BEFORE UPDATE OR DELETE ON public.analytical_amendment_events
 FOR EACH ROW EXECUTE FUNCTION public.guard_analytical_amendment_candidate();

-- This is deliberately not a general override of an original result. Candidate
-- review must account for the entire affected sample, including other pending
-- candidate revisions. Recorded errors block submission. Calculated or QC
-- dependencies are not silently carried into a new approval.
CREATE FUNCTION public.analytical_amendment_candidate_context(_request uuid,_result uuid,_revision integer)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $context$
 SELECT jsonb_build_object(
  'candidate',to_jsonb(c),'request_reason',a.reason,'sample_id',s.id,'sample_label',s.sample_id,'matrix',s.matrix,
  'source_version',a.source_version,'source_pdf_sha256',a.source_pdf_sha256,
  'cohort',coalesce((
    SELECT jsonb_agg(jsonb_build_object('id',rr.id,'sample_id',rr.sample_id,'updated_at',rr.updated_at,
     'config_id',rc.id,'department_id',rp.department_id,'lab_section',rp.lab_section,
     'entered_value',coalesce(cc.proposed_value->>'entered_value',issued.row->'analytical_value'->>'entered_value',rr.entered_value),
     'entered_unit',coalesce(cc.proposed_value->>'entered_unit',issued.row->'analytical_value'->>'entered_unit',rr.entered_unit),
     'canonical_value',CASE WHEN cc.proposed_value IS NOT NULL THEN cc.proposed_value->'canonical_value'
      WHEN issued.row IS NOT NULL THEN issued.row->'analytical_value'->'canonical_value' ELSE to_jsonb(rr.canonical_value) END,
     'canonical_unit',coalesce(cc.proposed_value->>'canonical_unit',issued.row->'analytical_value'->>'canonical_unit',rr.canonical_unit),
     'is_below_mdl',CASE WHEN cc.proposed_value IS NOT NULL THEN cc.proposed_value->'is_below_mdl'
      WHEN issued.row IS NOT NULL THEN issued.row->'analytical_value'->'is_below_mdl' ELSE to_jsonb(rr.is_below_mdl) END,
     'qualifier',CASE WHEN cc.proposed_value IS NOT NULL THEN cc.proposed_value->'qualifier'
      WHEN issued.row IS NOT NULL THEN issued.row->'analytical_value'->'qualifier' ELSE to_jsonb(rr.qualifier) END,
     'is_calculated',rr.is_calculated,'config_version',rc.updated_at,'parameter_version',to_jsonb(rp),
     'parameter_config',jsonb_build_object('matrix',rc.matrix,'mdl',rc.mdl,'loq',rc.loq,'canonical_unit',rc.canonical_unit,
      'parameter',jsonb_build_object('id',rp.id,'name',rp.name,'abbreviation',rp.abbreviation,'analyte_group',rp.analyte_group)))
     ORDER BY rr.id)
    FROM public.results rr JOIN public.parameter_configs rc ON rc.id=rr.parameter_config_id AND rc.organization_id=c.organization_id
    JOIN public.parameters rp ON rp.id=rc.parameter_id AND rp.organization_id=c.organization_id
    LEFT JOIN LATERAL(SELECT v AS row FROM jsonb_array_elements(latest.manifest->'results') v WHERE v->>'result_id'=rr.id::text LIMIT 1) issued ON true
    LEFT JOIN LATERAL(SELECT y.proposed_value FROM public.analytical_amendment_candidates y
     WHERE y.request_id=c.request_id AND y.result_id=rr.id AND y.organization_id=c.organization_id ORDER BY y.revision DESC LIMIT 1) cc ON true
    WHERE rr.sample_id=s.id AND rr.organization_id=c.organization_id),'[]'::jsonb),
  'flags',coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.validation_errors v
    JOIN public.results rr ON rr.id=v.result_id AND rr.organization_id=c.organization_id
    WHERE rr.sample_id=s.id AND v.organization_id=c.organization_id),'[]'::jsonb),
  'rules',coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.validation_rule_configs v
    WHERE v.organization_id=c.organization_id),'[]'::jsonb),
  'calculation_rules',coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.calculation_rule_configs v
    WHERE v.organization_id=c.organization_id),'[]'::jsonb),
  'blockers',to_jsonb(array_remove(ARRAY[
   CASE WHEN (SELECT to_jsonb(cfg) FROM (SELECT pc.*,p.result_type::text AS result_type,p.department_id,m.code AS method_code,m.name AS method_name
      FROM public.parameter_configs pc JOIN public.parameters p ON p.id=pc.parameter_id AND p.organization_id=c.organization_id
      JOIN public.methods m ON m.id=pc.method_id AND m.organization_id=c.organization_id
      WHERE pc.id=r.parameter_config_id AND pc.organization_id=c.organization_id) cfg) IS DISTINCT FROM c.method_context
    THEN 'Method configuration changed; record a new candidate against approved configuration' END,
   CASE WHEN EXISTS(SELECT 1 FROM public.validation_errors ve JOIN public.results rr ON rr.id=ve.result_id AND rr.organization_id=c.organization_id
      WHERE rr.sample_id=s.id AND ve.organization_id=c.organization_id AND ve.resolved IS NOT TRUE
      AND lower(ve.severity) NOT IN ('warning','info','advisory'))
    THEN 'Unresolved recorded integrity error' END,
   CASE WHEN EXISTS(SELECT 1 FROM public.results rr WHERE rr.sample_id=s.id AND rr.organization_id=c.organization_id AND rr.is_calculated)
     OR EXISTS(SELECT 1 FROM public.result_calculation_provenance cp JOIN public.results rr ON rr.calculation_provenance_id=cp.id
       AND rr.id=cp.result_id AND rr.organization_id=c.organization_id
       WHERE cp.organization_id=c.organization_id AND cp.input_snapshots @> jsonb_build_array(jsonb_build_object('result_id',r.id)))
    THEN 'Calculated dependent evidence requires controlled recalculation before approval' END,
   CASE WHEN s.sample_type NOT IN ('grab','composite') OR s.qc_parent_sample_id IS NOT NULL
     OR EXISTS(SELECT 1 FROM public.samples qs WHERE qs.organization_id=c.organization_id AND qs.project_id=s.project_id
       AND qs.status<>'cancelled' AND qs.qc_parent_sample_id=s.id)
     OR EXISTS(SELECT 1 FROM public.samples qs JOIN public.results qr ON qr.sample_id=qs.id AND qr.organization_id=c.organization_id
       WHERE qs.organization_id=c.organization_id AND qs.project_id=s.project_id AND qs.status<>'cancelled'
       AND qs.sample_type IN ('CS','FB','TB','EB','DUP','MS','MSD') AND qr.parameter_config_id=r.parameter_config_id
       AND (r.batch_id IS NULL OR qr.batch_id IS NULL OR qr.batch_id=r.batch_id))
    THEN 'Associated QC evidence requires recalculation or assessment before approval' END,
   CASE WHEN EXISTS(SELECT 1 FROM jsonb_array_elements(a.source_rows) v WHERE NOT EXISTS(
       SELECT 1 FROM public.analytical_amendment_candidates x WHERE x.request_id=a.id AND x.result_id=(v->>'result_id')::uuid
       AND x.organization_id=c.organization_id))
    THEN 'Other requested results still need correction candidates' END
   ]::text[],NULL)))
 FROM public.analytical_amendment_candidates c
 JOIN public.analytical_amendment_requests a ON a.id=c.request_id AND a.organization_id=c.organization_id AND a.project_id=c.project_id
 JOIN public.results r ON r.id=c.result_id AND r.organization_id=c.organization_id
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=c.organization_id AND s.project_id=c.project_id
 JOIN public.projects p ON p.id=c.project_id AND p.organization_id=c.organization_id
 CROSS JOIN LATERAL public.analytical_amendment_latest(c.organization_id,c.project_id) latest
 WHERE c.request_id=_request AND c.result_id=_result AND c.revision=_revision
 AND c.revision=(SELECT max(y.revision) FROM public.analytical_amendment_candidates y WHERE y.request_id=c.request_id AND y.result_id=c.result_id)
 AND a.cancelled_at IS NULL AND a.source_version=latest.version AND a.source_pdf_sha256=latest.pdf_sha256
 AND c.source_version=a.source_version AND c.source_pdf_sha256=a.source_pdf_sha256
 AND s.status='released' AND r.status='approved' AND r.is_calculated IS NOT TRUE AND p.status='completed'
$context$;
REVOKE ALL ON FUNCTION public.analytical_amendment_candidate_context(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.analytical_amendment_review_state(_request uuid,_result uuid,_revision integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $state$
DECLARE evidence jsonb; token text; event public.analytical_amendment_events%ROWTYPE;
 stage text; review public.analytical_amendment_events%ROWTYPE;
BEGIN
 evidence:=public.analytical_amendment_candidate_context(_request,_result,_revision);
 IF evidence IS NULL THEN RETURN NULL; END IF;
 IF octet_length(evidence::text)>5000000 THEN RAISE EXCEPTION 'Correction evidence too large' USING ERRCODE='54000'; END IF;
 token:=encode(pg_catalog.sha256(convert_to(evidence::text,'UTF8')),'hex');
 SELECT * INTO event FROM public.analytical_amendment_events e WHERE e.request_id=_request AND e.result_id=_result AND e.revision=_revision ORDER BY e.event_no DESC LIMIT 1;
 stage:=CASE WHEN event.event_no IS NULL THEN 'draft'
  WHEN event.action='returned_to_analyst' THEN 'returned_to_analyst'
  WHEN event.evidence_token<>token THEN 'stale'
  WHEN event.action IN ('submitted','returned_to_supervisor') THEN 'pending_review'
  ELSE event.action END;
 IF stage IN ('reviewed','approved') THEN
  SELECT * INTO review FROM public.analytical_amendment_events e WHERE e.request_id=_request AND e.result_id=_result AND e.revision=_revision
    AND e.action='reviewed' AND e.evidence_token=token AND e.event_no<=event.event_no ORDER BY e.event_no DESC LIMIT 1;
 END IF;
 RETURN jsonb_build_object('stage',stage,'event_no',coalesce(event.event_no,0),'token',token,
  'reviewed_by',review.actor_id,'reviewed_at',review.recorded_at,'last_actor',event.actor_id,
  'last_action',event.action,'last_reason',event.reason,'last_at',event.recorded_at,'evidence',evidence);
END;
$state$;
REVOKE ALL ON FUNCTION public.analytical_amendment_review_state(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.transition_analytical_amendment_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,
 _request_id uuid,_result_id uuid,_revision integer,_event_no integer,_token text,_action text,_reason text)
RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $transition$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); actor_name text; c public.analytical_amendment_candidates%ROWTYPE;
 current_state jsonb; evidence jsonb; stage text; config_id uuid; analyst uuid; former_owner boolean;
 why text:=regexp_replace(coalesce(_reason,''),'^[[:space:]]+|[[:space:]]+$','','g');
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab THEN
  RAISE EXCEPTION 'Laboratory identity changed' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Read committed required' USING ERRCODE='25001'; END IF;
 IF _request_id IS NULL OR _result_id IS NULL OR _revision IS NULL OR _revision<1 OR _event_no IS NULL OR _event_no<0
 OR _token IS NULL OR _token !~ '^[a-f0-9]{64}$' OR _action IS NULL OR _action NOT IN ('submitted','reviewed','returned_to_analyst','returned_to_supervisor','approved')
 OR length(why) NOT BETWEEN 1 AND 2000 THEN RAISE EXCEPTION 'Exact correction evidence and reason required' USING ERRCODE='22023'; END IF;
 SELECT nullif(btrim(p.full_name),'') INTO actor_name FROM public.profiles p WHERE p.id=actor AND p.organization_id=lab AND p.deactivated_at IS NULL;
 IF actor_name IS NULL THEN RAISE EXCEPTION 'Named active laboratory staff required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab AND p.status='completed' FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Issued laboratory project required' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM public.analytical_amendment_candidates x WHERE x.request_id=_request_id AND x.result_id=_result_id AND x.revision=_revision
  AND x.organization_id=lab AND x.project_id=_project_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Correction candidate unavailable' USING ERRCODE='42501'; END IF;
 SELECT r.parameter_config_id,r.entered_by,
  r.draft_handover_history @> jsonb_build_array(jsonb_build_object('from_actor',actor::text))
 INTO config_id,analyst,former_owner FROM public.results r WHERE r.id=c.result_id AND r.organization_id=lab;
 IF _action<>'submitted' AND former_owner IS NOT FALSE THEN
  RAISE EXCEPTION 'Former analytical owner cannot authorize this correction' USING ERRCODE='42501'; END IF;
 current_state:=public.analytical_amendment_review_state(_request_id,_result_id,_revision);
 IF current_state IS NULL OR current_state->>'token' IS DISTINCT FROM _token OR (current_state->>'event_no')::integer IS DISTINCT FROM _event_no THEN
  RAISE EXCEPTION 'Correction evidence changed; reload and confirm the current candidate' USING ERRCODE='40001';
 END IF;
 evidence:=current_state->'evidence'; stage:=current_state->>'stage';
 IF _action='submitted' THEN
  IF stage NOT IN ('draft','stale') OR actor IS DISTINCT FROM c.recorded_by OR actor IS DISTINCT FROM analyst OR NOT public.result_department_role(config_id,false) THEN
   RAISE EXCEPTION 'Assigned candidate analyst required' USING ERRCODE='42501'; END IF;
  IF evidence->'blockers' ? 'Unresolved recorded integrity error'
    OR evidence->'blockers' ? 'Method configuration changed; record a new candidate against approved configuration' THEN
   RAISE EXCEPTION 'Resolve integrity or method configuration before submission' USING ERRCODE='23514'; END IF;
 ELSIF _action='reviewed' OR (_action='returned_to_analyst' AND stage='pending_review') THEN
  IF stage<>'pending_review' OR actor=c.recorded_by OR actor=analyst OR NOT public.result_department_role(config_id,true) THEN
   RAISE EXCEPTION 'Independent assigned supervisor required' USING ERRCODE='42501'; END IF;
 ELSE
  IF stage<>'reviewed' OR actor=c.recorded_by OR actor=analyst OR actor::text=current_state->>'reviewed_by'
   OR NOT public.has_role(actor,'qa_officer') OR current_state->>'reviewed_by' IS NULL THEN
   RAISE EXCEPTION 'Independent QA authorization required' USING ERRCODE='42501'; END IF;
  IF _action='approved' AND jsonb_array_length(evidence->'blockers')>0 THEN
   RAISE EXCEPTION 'Resolve all correction dependencies before QA approval' USING ERRCODE='23514'; END IF;
 END IF;
 INSERT INTO public.analytical_amendment_events(request_id,result_id,revision,event_no,organization_id,action,evidence_token,evidence,actor_id,actor_name,reason)
 VALUES(_request_id,_result_id,_revision,_event_no+1,lab,_action,_token,evidence,actor,actor_name,why);
 RETURN _event_no+1;
END;
$transition$;
REVOKE ALL ON FUNCTION public.transition_analytical_amendment_for_actor(uuid,uuid,uuid,uuid,uuid,integer,integer,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.transition_analytical_amendment_for_actor(uuid,uuid,uuid,uuid,uuid,integer,integer,text,text,text) TO authenticated;

CREATE FUNCTION public.get_analytical_amendment_review_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $register$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); qa boolean; answer jsonb;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
 OR NOT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=actor AND p.organization_id=lab AND p.deactivated_at IS NULL AND nullif(btrim(p.full_name),'') IS NOT NULL)
 OR NOT (public.has_role(actor,'qa_officer') OR public.has_role(actor,'lab_supervisor'))
 OR NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab AND p.status='completed') THEN
  RAISE EXCEPTION 'Assigned supervisory or QA access required' USING ERRCODE='42501'; END IF;
 qa:=public.has_role(actor,'qa_officer');
 SELECT jsonb_build_object('actor_id',actor,'organization_id',lab,'project_id',_project_id,'rows',coalesce(jsonb_agg(
  jsonb_build_object('request_id',c.request_id,'result_id',c.result_id,'revision',c.revision,'sample',s.sample_id,
   'parameter',c.original_row->'metadata'->>'parameter_name','source_value',c.original_row->'analytical_value'->>'entered_value',
   'candidate_value',c.proposed_value->>'entered_value','unit',c.proposed_value->>'entered_unit','reason',c.reason,
   'recorded_by',c.recorded_by,'state',st.value-'evidence','blockers',st.value->'evidence'->'blockers',
   'flags',coalesce((SELECT jsonb_agg(v) FROM jsonb_array_elements(st.value->'evidence'->'flags') v WHERE v->>'result_id'=c.result_id::text),'[]'::jsonb),
   'qa_context',CASE WHEN qa THEN jsonb_build_object('cohort',st.value->'evidence'->'cohort','matrix',s.matrix,
     'sample_id',s.id,'rules',st.value->'evidence'->'rules','calculation_rules',st.value->'evidence'->'calculation_rules') ELSE NULL END,
   'can_review',public.result_department_role(r.parameter_config_id,true) AND actor<>c.recorded_by AND actor<>r.entered_by
     AND NOT (r.draft_handover_history @> jsonb_build_array(jsonb_build_object('from_actor',actor::text))),
   'can_qa',qa AND actor<>c.recorded_by AND actor<>r.entered_by AND actor::text IS DISTINCT FROM st.value->>'reviewed_by'
     AND NOT (r.draft_handover_history @> jsonb_build_array(jsonb_build_object('from_actor',actor::text))))
  ORDER BY s.sample_id,c.result_id),'[]'::jsonb)) INTO answer
 FROM public.analytical_amendment_candidates c JOIN public.results r ON r.id=c.result_id AND r.organization_id=lab
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
 CROSS JOIN LATERAL(SELECT public.analytical_amendment_review_state(c.request_id,c.result_id,c.revision) AS value) st
 WHERE c.organization_id=lab AND c.project_id=_project_id
 AND c.revision=(SELECT max(y.revision) FROM public.analytical_amendment_candidates y WHERE y.request_id=c.request_id AND y.result_id=c.result_id)
 AND (qa OR public.result_department_role(r.parameter_config_id,true))
 AND st.value IS NOT NULL AND st.value->>'stage' NOT IN ('draft','stale');
 IF octet_length(answer::text)>5000000 THEN RAISE EXCEPTION 'Correction review register too large' USING ERRCODE='54000'; END IF;
 RETURN answer;
END;
$register$;
REVOKE ALL ON FUNCTION public.get_analytical_amendment_review_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_analytical_amendment_review_for_actor(uuid,uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_analytical_amendment_work_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $work$
DECLARE lab uuid; answer jsonb;
BEGIN
 lab:=public.analytical_amendment_analyst_scope(_expected_actor,_expected_lab,_project_id,_department_id);
 SELECT jsonb_build_object('actor_id',auth.uid(),'organization_id',lab,'project_id',_project_id,'department_id',_department_id,
 'rows',coalesce(jsonb_agg(jsonb_build_object('request_id',x.request_id,'result_id',x.result_id,
  'source_version',x.source_version,'source_pdf_sha256',x.source_pdf_sha256,'sample',x.sample_label,
  'parameter',x.source_row->'metadata'->>'parameter_name','source_value',x.source_row->'analytical_value'->>'entered_value',
  'unit',x.source_row->'analytical_value'->>'entered_unit','request_reason',x.request_reason,
  'revision',coalesce(c.revision,0),'candidate_value',c.proposed_value->>'entered_value','candidate_reason',c.reason,'state',CASE WHEN c.revision IS NULL THEN NULL ELSE public.analytical_amendment_review_state(x.request_id,x.result_id,c.revision)-'evidence' END)
  ORDER BY x.sample_label,x.result_id),'[]'::jsonb))
 INTO answer FROM public.analytical_amendment_analyst_rows(lab,_project_id,_department_id) x
 LEFT JOIN LATERAL(SELECT y.revision,y.proposed_value,y.reason FROM public.analytical_amendment_candidates y
   WHERE y.organization_id=lab AND y.request_id=x.request_id AND y.result_id=x.result_id ORDER BY y.revision DESC LIMIT 1) c ON true;
 IF octet_length(answer::text)>5000000 THEN RAISE EXCEPTION 'Correction work register too large' USING ERRCODE='54000'; END IF;
 RETURN answer;
END;
$work$;

CREATE OR REPLACE FUNCTION public.record_analytical_amendment_candidate_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,
 _request_id uuid,_result_id uuid,_source_version integer,_source_pdf_sha256 text,_expected_revision integer,_value text,_reason text)
RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $candidate$
DECLARE lab uuid; source record; cfg record; prior record; previous_revision integer; proposal jsonb; candidate_state jsonb;
 why text:=regexp_replace(coalesce(_reason,''),'^[[:space:]]+|[[:space:]]+$','','g');
BEGIN
 lab:=public.analytical_amendment_analyst_scope(_expected_actor,_expected_lab,_project_id,_department_id);
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Read committed required' USING ERRCODE='25001'; END IF;
 IF _request_id IS NULL OR _result_id IS NULL OR _source_version IS NULL OR _source_pdf_sha256 IS NULL OR
  _source_pdf_sha256 !~ '^[a-f0-9]{64}$' OR _expected_revision IS NULL OR _expected_revision NOT BETWEEN 0 AND 9999
  OR length(why) NOT BETWEEN 1 AND 2000 THEN
  RAISE EXCEPTION 'Exact source, revision and reason required' USING ERRCODE='22023';
 END IF;
 -- All amendment intake/cancellation/store operations serialize on this lock.
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
 PERFORM public.analytical_amendment_analyst_scope(_expected_actor,_expected_lab,_project_id,_department_id);
 SELECT * INTO source FROM public.analytical_amendment_analyst_rows(lab,_project_id,_department_id) x
 WHERE x.request_id=_request_id AND x.result_id=_result_id AND x.source_version=_source_version AND x.source_pdf_sha256=_source_pdf_sha256;
 IF NOT FOUND THEN RAISE EXCEPTION 'Assigned current measured correction unavailable' USING ERRCODE='42501'; END IF;
 SELECT c.*,p.result_type::text AS result_type,p.department_id,m.code AS method_code,m.name AS method_name
 INTO cfg FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
 JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
 WHERE c.id=source.parameter_config_id AND c.organization_id=lab FOR SHARE OF c,p,m;
 IF NOT FOUND OR cfg.method_id IS DISTINCT FROM (source.source_row->'metadata'->>'method_id')::uuid
 OR cfg.canonical_unit IS DISTINCT FROM source.source_row->'metadata'->>'canonical_unit'
 OR cfg.matrix::text IS DISTINCT FROM source.source_row->'metadata'->>'matrix'
 OR cfg.updated_at IS DISTINCT FROM (source.source_row->'metadata'->>'config_updated_at')::timestamptz
 OR upper(btrim(cfg.method_code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2') THEN
  RAISE EXCEPTION 'Issued method configuration changed or requires calculated correction' USING ERRCODE='23514';
 END IF;
 SELECT y.revision,y.proposed_value INTO prior FROM public.analytical_amendment_candidates y
 WHERE y.request_id=_request_id AND y.result_id=_result_id AND y.organization_id=lab ORDER BY y.revision DESC LIMIT 1;
 previous_revision:=coalesce(prior.revision,0);
 IF previous_revision<>_expected_revision THEN RAISE EXCEPTION 'Correction candidate changed; reload' USING ERRCODE='40001'; END IF;
 IF previous_revision>0 THEN
  candidate_state:=public.analytical_amendment_review_state(_request_id,_result_id,previous_revision);
  IF candidate_state IS NULL OR candidate_state->>'stage' NOT IN ('draft','stale','returned_to_analyst') THEN
   RAISE EXCEPTION 'Submitted or approved correction requires controlled return before editing' USING ERRCODE='42501'; END IF;
 END IF;
 proposal:=public.parse_measured_entry_evidence(_value,cfg.result_type,cfg.canonical_unit,cfg.mdl,cfg.loq,cfg.min_value,cfg.max_value);
 IF proposal->>'entered_value' IS NOT DISTINCT FROM coalesce(prior.proposed_value->>'entered_value',source.source_row->'analytical_value'->>'entered_value') THEN
  RAISE EXCEPTION 'Enter a revised analytical value' USING ERRCODE='23514';
 END IF;
 INSERT INTO public.analytical_amendment_candidates(request_id,result_id,revision,organization_id,project_id,
  source_version,source_pdf_sha256,original_row,proposed_value,method_context,recorded_by,reason)
 VALUES(_request_id,_result_id,previous_revision+1,lab,_project_id,_source_version,_source_pdf_sha256,
  source.source_row,proposal,to_jsonb(cfg),auth.uid(),why);
 RETURN previous_revision+1;
END;
$candidate$;


CREATE FUNCTION public.guard_open_analytical_amendment_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $version$
BEGIN
 IF EXISTS(SELECT 1 FROM public.analytical_amendment_requests a WHERE a.project_id=NEW.project_id
  AND a.organization_id=NEW.organization_id AND a.cancelled_at IS NULL) THEN
   RAISE EXCEPTION 'Resolve the open analytical correction before changing certificate scope' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$version$;
REVOKE ALL ON FUNCTION public.guard_open_analytical_amendment_version() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_open_analytical_amendment_version BEFORE INSERT ON public.issued_certificate_amendments
 FOR EACH ROW EXECUTE FUNCTION public.guard_open_analytical_amendment_version();
