-- #15 REV-07: QA review deficiency returns immutable analytical evidence to assigned supervisors.
-- Existing analyst correction remains the draft route. Both routes use actor-bound revisions, audit and RLS.
CREATE OR REPLACE FUNCTION public.guard_result_workflow()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp
AS $$
DECLARE
 actor uuid := auth.uid();
 lab uuid := public.get_my_org_id();
 row_sample uuid;
 row_config uuid;
 row_org uuid;
 open_project boolean;
 reserved_method boolean;
 has_value boolean;
 transition_comparison public.results%ROWTYPE;
BEGIN
 -- Privileged offline seed/migration sessions only; service-role API writes
 -- without an accountable user are not an alternate workflow.
 IF current_user IN ('postgres','supabase_admin') AND actor IS NULL THEN
   IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
 END IF;
 IF actor IS NULL OR lab IS NULL THEN RAISE EXCEPTION 'Result workflow requires a laboratory user' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN
   row_sample:=OLD.sample_id; row_config:=OLD.parameter_config_id; row_org:=OLD.organization_id;
 ELSE
   row_sample:=NEW.sample_id; row_config:=NEW.parameter_config_id; row_org:=NEW.organization_id;
 END IF;
 SELECT ctx.open_project,ctx.reserved_method INTO open_project,reserved_method
 FROM public.result_workflow_context(row_sample,row_config) ctx;
 IF row_org IS DISTINCT FROM lab OR NOT open_project THEN
   RAISE EXCEPTION 'Result references must belong to an unreleased laboratory project' USING ERRCODE='42501';
 END IF;
 IF TG_OP='DELETE' THEN
   IF OLD.status<>'draft' OR nullif(btrim(OLD.entered_value),'') IS NOT NULL OR OLD.canonical_value IS NOT NULL OR OLD.draft_edit_number>0 OR OLD.draft_handover_history<>'[]'::jsonb THEN
     RAISE EXCEPTION 'Only empty draft placeholders may be deleted' USING ERRCODE='42501';
   END IF;
   RETURN OLD;
 END IF;
 has_value:=nullif(btrim(NEW.entered_value),'') IS NOT NULL;
 IF TG_OP='INSERT' THEN
   IF NEW.status<>'draft' OR NEW.entered_by IS DISTINCT FROM actor OR NEW.draft_handover_history<>'[]'::jsonb
     OR NEW.reviewed_by IS NOT NULL OR NEW.reviewed_at IS NOT NULL OR NEW.review_notes IS NOT NULL
     OR NEW.approved_by IS NOT NULL OR NEW.approved_at IS NOT NULL OR NEW.approval_notes IS NOT NULL
     OR NEW.rejected_by IS NOT NULL OR NEW.rejected_at IS NOT NULL OR NEW.rejection_reason IS NOT NULL
     OR NEW.previous_value IS NOT NULL OR NEW.revision_reason IS NOT NULL OR coalesce(NEW.revision_number,0)<>0
     OR NEW.is_calculated IS TRUE OR NEW.calculation_provenance_id IS NOT NULL
     OR ((has_value OR NEW.canonical_value IS NOT NULL) AND reserved_method) THEN
     RAISE EXCEPTION 'New results must be unreviewed measured drafts' USING ERRCODE='42501';
   END IF;
   IF NOT public.result_department_role(row_config,false) AND NOT (
      NOT has_value AND NEW.canonical_value IS NULL AND
      (public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'))) THEN
     RAISE EXCEPTION 'Analyst department assignment required for result entry' USING ERRCODE='42501';
   END IF;
   NEW.entered_at:=CASE WHEN has_value THEN now() ELSE NULL END;
   RETURN NEW;
 END IF;
 -- Only the checked handover RPC may change ownership of a saved draft.
 IF current_user IN ('postgres','supabase_admin') AND OLD.status='draft' AND NEW.status='draft'
   AND NOT OLD.is_calculated AND NOT reserved_method AND OLD.entered_by IS NOT NULL
   AND NEW.entered_by IS NOT NULL AND NEW.entered_by<>OLD.entered_by
   AND (public.is_admin(actor) OR public.result_department_role(row_config,true))
   AND jsonb_array_length(NEW.draft_handover_history)=jsonb_array_length(OLD.draft_handover_history)+1
   AND NEW.draft_handover_history - (jsonb_array_length(NEW.draft_handover_history)-1)=OLD.draft_handover_history
   AND NEW.draft_handover_history->(-1)->>'from_actor'=OLD.entered_by::text
   AND NEW.draft_handover_history->(-1)->>'to_actor'=NEW.entered_by::text
   AND NEW.draft_handover_history->(-1)->>'authorized_by'=actor::text
   AND (to_jsonb(NEW)-ARRAY['entered_by','draft_handover_history','updated_at'])
     IS NOT DISTINCT FROM (to_jsonb(OLD)-ARRAY['entered_by','draft_handover_history','updated_at']) THEN
   RETURN NEW;
 END IF;
 IF NEW.draft_handover_history IS DISTINCT FROM OLD.draft_handover_history THEN
   RAISE EXCEPTION 'Draft handover history is immutable outside authorized transfer' USING ERRCODE='42501';
 END IF;
 -- Former analytical owners cannot review, approve, reject or reopen their own work.
 IF OLD.status<>NEW.status AND NOT (OLD.status='draft' AND NEW.status='pending_review')
   AND OLD.draft_handover_history @> jsonb_build_array(jsonb_build_object('from_actor',actor::text)) THEN
   RAISE EXCEPTION 'Former analytical owner cannot authorize this result' USING ERRCODE='42501';
 END IF;
 -- The QA correction RPC is privileged but may make only this exact transition.
 IF current_user IN ('postgres','supabase_admin') AND OLD.status='approved'
   AND NEW.status='draft' AND OLD.organization_id=lab
   AND public.has_role(actor,'qa_officer') AND OLD.entered_by IS NOT NULL
   AND OLD.entered_by<>actor AND OLD.is_calculated IS NOT TRUE
   AND NEW.previous_value IS NOT DISTINCT FROM OLD.entered_value
   AND NEW.revision_number=coalesce(OLD.revision_number,0)+1
   AND nullif(btrim(NEW.revision_reason),'') IS NOT NULL
   AND length(NEW.revision_reason)<=2000
   AND NEW.rejection_reason=NEW.revision_reason
   AND NEW.rejected_by=actor AND NEW.rejected_at IS NOT NULL
   AND NEW.reviewed_by IS NULL AND NEW.reviewed_at IS NULL AND NEW.review_notes IS NULL
   AND NEW.approved_by IS NULL AND NEW.approved_at IS NULL AND NEW.approval_notes IS NULL
   AND (to_jsonb(NEW)-ARRAY['status','updated_at','previous_value','revision_number','revision_reason','rejection_reason','rejected_by','rejected_at','reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes'])
       IS NOT DISTINCT FROM
       (to_jsonb(OLD)-ARRAY['status','updated_at','previous_value','revision_number','revision_reason','rejection_reason','rejected_by','rejected_at','reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes']) THEN
   RETURN NEW;
 END IF;
 -- The calculated-result RPC may write exactly the value from an immutable
 -- server-created proof into an existing blank or calculated draft.
 IF current_user IN ('postgres','supabase_admin') AND OLD.status='draft' AND NEW.status='draft'
    AND NEW.is_calculated AND OLD.organization_id=lab AND NEW.entered_by=actor
    AND public.result_department_role(row_config,false)
    AND ((OLD.is_calculated AND OLD.entered_by=actor) OR (NOT OLD.is_calculated
      AND nullif(btrim(OLD.entered_value),'') IS NULL AND OLD.canonical_value IS NULL))
    AND NEW.qualifier IS NULL AND NEW.is_below_mdl IS FALSE
    AND EXISTS (SELECT 1 FROM public.result_calculation_provenance p
      WHERE p.id=NEW.calculation_provenance_id AND p.result_id=OLD.id AND p.organization_id=lab
      AND p.sample_id=OLD.sample_id AND p.calculated_by=actor
      AND p.output_value=NEW.canonical_value AND p.output_value::text=NEW.entered_value
      AND p.output_unit=NEW.canonical_unit AND p.output_unit=NEW.entered_unit)
    AND public.hardness_provenance_current(OLD.id,NEW.calculation_provenance_id,true)
    AND (to_jsonb(NEW)-ARRAY['is_calculated','calculation_provenance_id','entered_value','canonical_value','entered_unit','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','updated_at'])
      IS NOT DISTINCT FROM
      (to_jsonb(OLD)-ARRAY['is_calculated','calculation_provenance_id','entered_value','canonical_value','entered_unit','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','updated_at']) THEN
   RETURN NEW;
 END IF;
 -- A QA correction invalidates dependent computed rows atomically before
 -- reopening their measured input. Historical evidence stays in provenance
 -- and approval snapshots; the blank draft cannot enter review.
 IF current_user IN ('postgres','supabase_admin') AND public.has_role(actor,'qa_officer')
    AND OLD.organization_id=lab AND OLD.is_calculated AND OLD.calculation_provenance_id IS NOT NULL
    AND NEW.is_calculated AND NEW.status='draft' AND NEW.calculation_provenance_id IS NULL
    AND NEW.entered_value IS NULL AND NEW.canonical_value IS NULL AND NEW.entered_unit IS NULL AND NEW.canonical_unit IS NULL
    AND NEW.qualifier IS NULL AND NEW.is_below_mdl IS FALSE AND NEW.entered_at IS NULL
    AND NEW.reviewed_by IS NULL AND NEW.reviewed_at IS NULL AND NEW.review_notes IS NULL
    AND NEW.approved_by IS NULL AND NEW.approved_at IS NULL AND NEW.approval_notes IS NULL
    AND NEW.previous_value IS NOT DISTINCT FROM OLD.entered_value AND NEW.revision_number=coalesce(OLD.revision_number,0)+1
    AND (NEW.revision_reason='Calculated result invalidated by measured-input correction'
      OR (OLD.status='approved' AND nullif(btrim(NEW.revision_reason),'') IS NOT NULL AND length(NEW.revision_reason)<=2000))
    AND NEW.rejection_reason=NEW.revision_reason AND NEW.rejected_by=actor AND NEW.rejected_at IS NOT NULL
    AND (to_jsonb(NEW)-ARRAY['status','calculation_provenance_id','entered_value','canonical_value','entered_unit','canonical_unit','qualifier','is_below_mdl','entered_at','updated_at','previous_value','revision_number','revision_reason','rejection_reason','rejected_by','rejected_at','reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes'])
      IS NOT DISTINCT FROM
      (to_jsonb(OLD)-ARRAY['status','calculation_provenance_id','entered_value','canonical_value','entered_unit','canonical_unit','qualifier','is_below_mdl','entered_at','updated_at','previous_value','revision_number','revision_reason','rejection_reason','rejected_by','rejected_at','reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes']) THEN
   RETURN NEW;
 END IF;
 IF OLD.status='approved' OR OLD.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Approved results require a controlled correction workflow' USING ERRCODE='42501';
 END IF;
 IF OLD.status='draft' AND NEW.status='draft' THEN
   IF OLD.is_calculated OR NEW.is_calculated OR NEW.calculation_provenance_id IS NOT NULL
      OR ((has_value OR NEW.canonical_value IS NOT NULL) AND reserved_method) THEN
      RAISE EXCEPTION 'Calculated values must be produced by the authorized calculation workflow' USING ERRCODE='42501';
   END IF;
   IF NOT public.result_department_role(OLD.parameter_config_id,false)
     OR (OLD.entered_by IS DISTINCT FROM actor AND
         (nullif(btrim(OLD.entered_value),'') IS NOT NULL OR OLD.canonical_value IS NOT NULL OR OLD.draft_edit_number>0 OR OLD.draft_handover_history<>'[]'::jsonb))
     OR NEW.entered_by IS DISTINCT FROM actor
     OR (to_jsonb(NEW)-ARRAY['entered_value','entered_unit','canonical_value','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','analyst_notes','analysis_date','instrument_id','batch_id','draft_edit_reason','draft_edit_number','updated_at'])
        IS DISTINCT FROM
        (to_jsonb(OLD)-ARRAY['entered_value','entered_unit','canonical_value','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','analyst_notes','analysis_date','instrument_id','batch_id','draft_edit_reason','draft_edit_number','updated_at']) THEN
     RAISE EXCEPTION 'Only assigned analysts may edit their draft values or claim an empty placeholder' USING ERRCODE='42501';
   END IF;
   NEW.entered_at:=CASE WHEN has_value THEN now() ELSE NULL END;
   RETURN NEW;
 END IF;
 -- On a transition, permit only the current UI's status/actor/time/reason
 -- fields. All analytical inputs, keys, ownership and prior provenance freeze.
 -- REV-15: avoid serializing both wide result records into JSONB for
 -- every row of the 4,000-result review. Copy the typed row, neutralize
 -- exactly the same allowlist, and compare every remaining column with
 -- null-safe composite equality (including any future columns).
 transition_comparison := NEW;
 transition_comparison.status := OLD.status;
 transition_comparison.updated_at := OLD.updated_at;
 transition_comparison.reviewed_by := OLD.reviewed_by;
 transition_comparison.reviewed_at := OLD.reviewed_at;
 transition_comparison.approved_by := OLD.approved_by;
 transition_comparison.approved_at := OLD.approved_at;
 transition_comparison.rejected_by := OLD.rejected_by;
 transition_comparison.rejected_at := OLD.rejected_at;
 transition_comparison.rejection_reason := OLD.rejection_reason;
 transition_comparison.submission_warning_explanation := OLD.submission_warning_explanation;
 IF transition_comparison IS DISTINCT FROM OLD THEN
   RAISE EXCEPTION 'Cannot change analytical data during a workflow transition' USING ERRCODE='42501';
 END IF;
 IF NEW.status IN ('pending_review','reviewed','approved') AND OLD.is_calculated IS NOT TRUE AND reserved_method THEN RAISE EXCEPTION 'Reserved calculation method requires authoritative calculated evidence' USING ERRCODE='23514'; END IF;
 IF NEW.status IN ('pending_review','reviewed','approved') AND OLD.is_calculated
   AND (NOT public.hardness_provenance_current(OLD.id,OLD.calculation_provenance_id,true)
     OR NOT EXISTS (SELECT 1 FROM public.result_calculation_provenance p WHERE p.id=OLD.calculation_provenance_id
        AND p.result_id=OLD.id AND p.organization_id=lab AND p.sample_id=OLD.sample_id
        AND p.output_value=OLD.canonical_value AND p.output_value::text=OLD.entered_value
        AND p.output_unit=OLD.canonical_unit AND p.output_unit=OLD.entered_unit)) THEN
   RAISE EXCEPTION 'Calculated evidence is missing or stale; recalculate before review' USING ERRCODE='23514';
 END IF;
 -- Discard all caller-supplied approval actors and timestamps.
 NEW.reviewed_by:=OLD.reviewed_by; NEW.reviewed_at:=OLD.reviewed_at;
 NEW.approved_by:=OLD.approved_by; NEW.approved_at:=OLD.approved_at;
 NEW.rejected_by:=OLD.rejected_by; NEW.rejected_at:=OLD.rejected_at;
 IF NEW.status<>'draft' AND NOT (OLD.status='reviewed' AND NEW.status='pending_review') THEN NEW.rejection_reason:=OLD.rejection_reason; END IF;
 IF OLD.status='draft' AND NEW.status='pending_review'
    AND OLD.entered_by=actor AND public.result_department_role(row_config,false) AND has_value THEN
   NEW.reviewed_by:=NULL; NEW.reviewed_at:=NULL; NEW.approved_by:=NULL; NEW.approved_at:=NULL;
 ELSIF OLD.status='pending_review' AND NEW.status='reviewed'
    AND public.result_department_role(row_config,true) AND has_value
    AND OLD.entered_by IS NOT NULL AND OLD.entered_by<>actor THEN
   NEW.reviewed_by:=actor; NEW.reviewed_at:=now();
 ELSIF OLD.status='reviewed' AND NEW.status='approved'
    AND public.has_role(actor,'qa_officer') AND has_value
    AND OLD.entered_by IS NOT NULL AND OLD.reviewed_by IS NOT NULL AND OLD.reviewed_at IS NOT NULL
    AND OLD.entered_by<>actor AND OLD.reviewed_by<>actor AND OLD.reviewed_by<>OLD.entered_by THEN
   NEW.approved_by:=actor; NEW.approved_at:=clock_timestamp();
 ELSIF OLD.status='reviewed' AND NEW.status='pending_review'
    AND public.has_role(actor,'qa_officer') AND has_value
    AND OLD.entered_by IS NOT NULL AND OLD.reviewed_by IS NOT NULL AND OLD.reviewed_at IS NOT NULL
    AND OLD.entered_by<>actor AND OLD.reviewed_by<>actor AND OLD.reviewed_by<>OLD.entered_by
    AND nullif(btrim(NEW.rejection_reason),'') IS NOT NULL
    AND length(NEW.rejection_reason)<=2000 THEN
   -- Review deficiency, not an analytical correction. Freeze every value and
   -- the original analyst; clear the review stamp and require fresh review.
   NEW.rejected_by:=actor; NEW.rejected_at:=clock_timestamp();
   NEW.reviewed_by:=NULL; NEW.reviewed_at:=NULL; NEW.approved_by:=NULL; NEW.approved_at:=NULL;
 ELSIF NEW.status='draft' AND (
    (OLD.status='pending_review' AND public.result_department_role(row_config,true))
    OR (OLD.status='reviewed' AND public.has_role(actor,'qa_officer')))
    AND OLD.entered_by IS NOT NULL AND OLD.entered_by<>actor
    AND nullif(btrim(NEW.rejection_reason),'') IS NOT NULL THEN
   NEW.rejected_by:=actor; NEW.rejected_at:=now();
   NEW.reviewed_by:=NULL; NEW.reviewed_at:=NULL; NEW.approved_by:=NULL; NEW.approved_at:=NULL;
 ELSE
   RAISE EXCEPTION 'Invalid result transition, missing value, or separation of duties violation' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.transition_review_results(_project_id uuid, _stage public.result_status, _action text, _items jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  next_status public.result_status;
  affected integer;
BEGIN
  IF actor IS NULL OR lab IS NULL OR _stage IS NULL OR _stage NOT IN ('pending_review','reviewed')
    OR NOT (CASE WHEN _stage='pending_review' THEN public.has_role(actor,'lab_supervisor')
                 ELSE public.has_role(actor,'qa_officer') END) THEN
    RAISE EXCEPTION 'Authorized review role required' USING ERRCODE='42501';
  END IF;
  IF _action IS NULL OR (_action NOT IN ('approve','reject','return_supervisor') OR (_action='return_supervisor' AND _stage<>'reviewed')) OR jsonb_typeof(_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid review batch' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(_items) NOT BETWEEN 1 AND 5000 THEN
    RAISE EXCEPTION 'Select 1 to 5000 results' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(_items) e
    WHERE jsonb_typeof(e) IS DISTINCT FROM 'object'
       OR jsonb_typeof(e->'id') IS DISTINCT FROM 'string'
       OR jsonb_typeof(e->'expectedUpdatedAt') IS DISTINCT FROM 'string'
       OR (_action IN ('reject','return_supervisor') AND (jsonb_typeof(e->'reason') IS DISTINCT FROM 'string' OR nullif(btrim(e->>'reason'),'') IS NULL))) THEN
    RAISE EXCEPTION 'Invalid review item' USING ERRCODE='22023';
  END IF;
  IF (SELECT count(DISTINCT (e->>'id')::uuid) FROM jsonb_array_elements(_items) e) <> jsonb_array_length(_items) THEN
    RAISE EXCEPTION 'Duplicate result in review batch' USING ERRCODE='22023';
  END IF;
  next_status := CASE WHEN _action='return_supervisor' THEN 'pending_review'::public.result_status
                      WHEN _action='reject' THEN 'draft'::public.result_status
                      WHEN _stage='pending_review' THEN 'reviewed'::public.result_status ELSE 'approved'::public.result_status END;
  -- Acquire the same parent lock used by confirmation and child writes before
  -- touching rows. This also serializes unconfirmed legacy calls/rejections
  -- without imposing a different row-lock order on competing batch operations.
  PERFORM public.lock_project_for_review_confirmation(actor,lab,_project_id,_stage);
  -- One set-based statement, not 4,000 independent update plans. Invoker RLS,
  -- version checks and every row-level workflow/audit/evidence trigger remain
  -- in force. A missing, stale or inaccessible row aborts the entire statement.
  UPDATE public.results r SET status=next_status,
    rejection_reason=CASE WHEN _action IN ('reject','return_supervisor') THEN i.reason ELSE r.rejection_reason END
  FROM jsonb_to_recordset(_items) AS i(id uuid,"expectedUpdatedAt" timestamptz,reason text),
    public.samples s
  WHERE r.id=i.id AND r.organization_id=lab AND r.status=_stage
    AND r.updated_at=i."expectedUpdatedAt"
    AND s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id;
  GET DIAGNOSTICS affected = ROW_COUNT;
  IF affected<>jsonb_array_length(_items) THEN
    RAISE EXCEPTION 'Review conflict: result changed or is not authorized. No batch changes committed.' USING ERRCODE='PT409';
  END IF;
  RETURN affected;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_authenticated_result_updates()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $notice$
BEGIN
 IF auth.uid() IS NULL THEN RETURN NULL; END IF;
 -- Source-row organization and all catalogue joins remain explicit.
 -- DISTINCT is applied only to role-derived recipients, just as in the
 -- old row trigger; do not collapse notifications across different results.
 WITH changed AS MATERIALIZED (
   SELECT n.id,n.organization_id AS lab,n.entered_by,n.reviewed_by,n.approved_by,n.rejected_by,
     n.rejection_reason,o.status AS old_status,n.status AS new_status,
     s.sample_id AS sample_label,p.code AS project_code,a.department_id AS dept,a.lab_section AS section
   FROM notified_result_old o JOIN notified_result_new n USING(id)
   JOIN public.samples s ON s.id=n.sample_id AND s.organization_id=n.organization_id
   JOIN public.projects p ON p.id=s.project_id AND p.organization_id=n.organization_id
   JOIN public.parameter_configs c ON c.id=n.parameter_config_id AND c.organization_id=n.organization_id
   JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=n.organization_id
   WHERE o.status IS DISTINCT FROM n.status
 ), role_notices AS (
   SELECT DISTINCT ur.user_id,'Result awaiting review'::text AS title,
     'Sample '||c.sample_label||' in project '||c.project_code||' is awaiting review.' AS message,
     'info'::text AS kind,c.entered_by AS source_id,c.id,'/review'::text AS link,c.lab
   FROM changed c JOIN public.user_roles ur ON ur.organization_id=c.lab AND ur.role='lab_supervisor'
   JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='draft' AND c.new_status='pending_review'
     AND ur.user_id IS DISTINCT FROM c.entered_by
     AND ((c.dept IS NOT NULL AND ur.department_id=c.dept)
       OR (c.dept IS NULL AND ur.department_id IS NULL AND ur.lab_section=c.section))
   UNION ALL
   SELECT DISTINCT ur.user_id,'Result returned for supervisory review',
     'Sample '||c.sample_label||' in project '||c.project_code||' requires renewed technical review. Reason: '||c.rejection_reason,
     'error',c.rejected_by,c.id,'/review',c.lab
   FROM changed c JOIN public.user_roles ur ON ur.organization_id=c.lab AND ur.role='lab_supervisor'
   JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='reviewed' AND c.new_status='pending_review'
     AND ur.user_id IS DISTINCT FROM c.entered_by AND ur.user_id IS DISTINCT FROM c.rejected_by
     AND ((c.dept IS NOT NULL AND ur.department_id=c.dept)
       OR (c.dept IS NULL AND ur.department_id IS NULL AND ur.lab_section=c.section))
   UNION ALL
   SELECT DISTINCT ur.user_id,'Result awaiting QA approval',
     'Sample '||c.sample_label||' in project '||c.project_code||' is awaiting QA approval.',
     'info',c.reviewed_by,c.id,'/review',c.lab
   FROM changed c JOIN public.user_roles ur ON ur.organization_id=c.lab AND ur.role='qa_officer'
   JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='pending_review' AND c.new_status='reviewed'
     AND ur.user_id IS DISTINCT FROM c.entered_by AND ur.user_id IS DISTINCT FROM c.reviewed_by
   UNION ALL
   SELECT DISTINCT ur.user_id,'Result Approved',
     'Result for sample '||c.sample_label||' in project '||c.project_code||' has been approved.',
     'success',c.approved_by,c.id,'/reports',c.lab
   FROM changed c JOIN public.user_roles ur ON ur.organization_id=c.lab AND ur.role='admin'
   JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='reviewed' AND c.new_status='approved'
     AND ur.user_id IS DISTINCT FROM c.approved_by AND ur.user_id IS DISTINCT FROM c.entered_by
 ), owner_notices AS (
   SELECT u.id AS user_id,'Result Reviewed'::text AS title,
     'Your result for sample '||c.sample_label||' has been reviewed.' AS message,
     'info'::text AS kind,c.reviewed_by AS source_id,c.id,'/results'::text AS link,c.lab
   FROM changed c JOIN public.profiles u ON u.id=c.entered_by AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='pending_review' AND c.new_status='reviewed'
   UNION ALL
   SELECT u.id,'Result Approved','Your result for sample '||c.sample_label||' has been approved.',
     'success',c.approved_by,c.id,'/results',c.lab
   FROM changed c JOIN public.profiles u ON u.id=c.entered_by AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='reviewed' AND c.new_status='approved'
   UNION ALL
   SELECT u.id,'Result returned for correction','Your result for sample '||c.sample_label||
     ' was returned. Reason: '||coalesce(c.rejection_reason,'No reason provided'),
     'error',c.rejected_by,c.id,'/results',c.lab
   FROM changed c JOIN public.profiles u ON u.id=c.entered_by AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE (c.new_status='draft' AND c.old_status IN ('pending_review','reviewed','approved') AND c.rejected_by IS NOT NULL)
      OR (c.new_status='rejected' AND c.old_status<>'rejected')
 )
 INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
 SELECT user_id,title,message,kind,source_id,'result',id,link,lab FROM role_notices
 UNION ALL
 SELECT user_id,title,message,kind,source_id,'result',id,link,lab FROM owner_notices;
 RETURN NULL;
END;
$notice$;

CREATE OR REPLACE FUNCTION public.result_feedback_history_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_result_id uuid,
 _expected_updated_at timestamptz,
 _before_created_at timestamptz DEFAULT NULL,_before_id uuid DEFAULT NULL
) RETURNS TABLE(
 id uuid,organization_id uuid,result_id uuid,result_updated_at timestamptz,
 created_at timestamptz,event_kind text,actor_id uuid,actor_name text,actor_source text,
 from_status text,to_status text,reason text,analyst_note text
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $feedback$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); current_revision timestamptz;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Feedback history access denied' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL OR (_before_created_at IS NULL) <> (_before_id IS NULL) THEN
   RAISE EXCEPTION 'Invalid feedback history revision or cursor' USING ERRCODE='22023';
 END IF;
 SELECT r.updated_at INTO current_revision
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
 WHERE r.id=_result_id AND r.organization_id=lab AND s.project_id=_project_id
   AND (public.is_admin(actor) OR public.has_role(actor,'qa_officer')
     OR public.result_department_role(r.parameter_config_id,true)
     OR (r.entered_by=actor AND public.result_department_role(r.parameter_config_id,false)));
 IF NOT FOUND THEN RAISE EXCEPTION 'Feedback history access denied' USING ERRCODE='42501'; END IF;
 IF current_revision IS DISTINCT FROM _expected_updated_at THEN
   RAISE EXCEPTION 'Result changed; reload feedback history' USING ERRCODE='PT409';
 END IF;
 RETURN QUERY
 SELECT a.id,a.organization_id,_result_id,current_revision,a.created_at::timestamptz,
   e.kind,a.user_id,nullif(btrim(p.full_name),''),a.actor_source::text,
   a.previous_value->>'status',a.new_value->>'status',
   CASE WHEN e.kind IN ('rejected','reopened') THEN
     CASE WHEN e.kind='reopened' THEN a.new_value->>'revision_reason' ELSE a.new_value->>'rejection_reason' END
   END,
   CASE WHEN e.kind IN ('note_saved','resubmitted') THEN a.new_value->>'analyst_notes' END
 FROM public.audit_logs a
 LEFT JOIN public.profiles p ON p.id=a.user_id AND p.organization_id=lab
 CROSS JOIN LATERAL (SELECT CASE
   WHEN ((a.new_value->>'status'='draft' AND a.previous_value->>'status' IN ('pending_review','reviewed'))
     OR (a.new_value->>'status'='pending_review' AND a.previous_value->>'status'='reviewed'))
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL THEN 'rejected'
   WHEN a.new_value->>'status'='draft' AND a.previous_value->>'status'='approved'
     AND nullif(btrim(a.new_value->>'revision_reason'),'') IS NOT NULL THEN 'reopened'
   WHEN a.previous_value->>'status'='draft' AND a.new_value->>'status'='pending_review'
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL THEN 'resubmitted'
   WHEN a.previous_value->>'status'='draft' AND a.new_value->>'status'='draft'
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL
     AND (a.previous_value->>'analyst_notes') IS DISTINCT FROM (a.new_value->>'analyst_notes') THEN 'note_saved'
 END AS kind) e
 WHERE a.organization_id=lab AND a.entity_type='results' AND a.entity_id=_result_id
   AND a.action='update' AND e.kind IS NOT NULL
   AND (_before_created_at IS NULL OR (a.created_at,a.id)<(_before_created_at,_before_id))
 ORDER BY a.created_at DESC,a.id DESC LIMIT 51;
END;
$feedback$;
