-- #15/REV-15: supervisor scale retry spent 1.08 s resolving actor scope
-- 16,030 times and 0.41 s resolving department roles 8,000 times.
-- Reuse the active laboratory, config and parameter inside each guard call.
-- No transaction cache, no caller-supplied identity, no role relaxation,
-- no change to RLS, timeout, parent locks or durable evidence.
CREATE FUNCTION public.result_workflow_context_bound(_sample uuid,_config uuid,_need_supervisor boolean)
RETURNS TABLE(lab_id uuid,open_project boolean,reserved_method boolean,supervisor_allowed boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $context$
DECLARE
 lab uuid := public.get_my_org_id();
 actor uuid := auth.uid();
 parameter_department public.parameters.department_id%TYPE;
 parameter_section public.parameters.lab_section%TYPE;
 sample_project uuid;
 config_parameter uuid;
 config_method uuid;
BEGIN
 -- The first join-based implementation passed 1,408 assertions but the
 -- slow-runner profile spent 4.8s in 4,000 context calls. Avoid the generic
 -- multi-table join plan and repeated scanning of the larger sample table.
 -- Each lookup is constrained by its primary key and the active actor's lab.
 lab_id:=lab;
 open_project:=false;
 supervisor_allowed:=false;
 reserved_method:=false;
 IF lab IS NULL THEN RETURN NEXT; RETURN; END IF;
 SELECT s.project_id INTO sample_project FROM public.samples s
 WHERE s.id=_sample AND s.organization_id=lab AND s.status<>'released';
 IF NOT FOUND THEN RETURN NEXT; RETURN; END IF;
 PERFORM 1 FROM public.projects p
 WHERE p.id=sample_project AND p.organization_id=lab AND p.results_issued_date IS NULL;
 IF NOT FOUND THEN RETURN NEXT; RETURN; END IF;
 SELECT c.parameter_id,c.method_id INTO config_parameter,config_method
 FROM public.parameter_configs c WHERE c.id=_config AND c.organization_id=lab;
 IF NOT FOUND THEN RETURN NEXT; RETURN; END IF;
 SELECT a.department_id,a.lab_section INTO parameter_department,parameter_section
 FROM public.parameters a WHERE a.id=config_parameter AND a.organization_id=lab;
 IF NOT FOUND THEN RETURN NEXT; RETURN; END IF;
 open_project:=true;
 SELECT coalesce(upper(btrim(m.code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2'),false)
 INTO reserved_method FROM public.methods m WHERE m.id=config_method AND m.organization_id=lab;
 reserved_method:=coalesce(reserved_method,false);
 IF _need_supervisor IS TRUE THEN
   -- The same department predicate as result_department_role(config,true),
   -- using the already verified active profile, config and parameter.
   SELECT EXISTS (
     SELECT 1 FROM public.user_roles ur
     WHERE ur.organization_id=lab AND ur.user_id=actor AND ur.role='lab_supervisor'
     AND ((parameter_department IS NOT NULL AND ur.department_id=parameter_department
       AND EXISTS (SELECT 1 FROM public.departments d WHERE d.id=parameter_department AND d.organization_id=lab))
       OR (parameter_department IS NULL AND ur.department_id IS NULL AND ur.lab_section=parameter_section))
   ) INTO supervisor_allowed;
 END IF;
 RETURN NEXT;
END;
$context$;
REVOKE ALL ON FUNCTION public.result_workflow_context_bound(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.result_workflow_context_bound(uuid,uuid,boolean) TO authenticated,service_role;

CREATE OR REPLACE FUNCTION public.guard_result_workflow()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp
AS $$
DECLARE
 actor uuid := auth.uid();
 lab uuid;
 needs_supervisor boolean:=false;
 supervisor_allowed boolean;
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
 IF actor IS NULL THEN RAISE EXCEPTION 'Result workflow requires a laboratory user' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN
   row_sample:=OLD.sample_id; row_config:=OLD.parameter_config_id; row_org:=OLD.organization_id;
 ELSE
   row_sample:=NEW.sample_id; row_config:=NEW.parameter_config_id; row_org:=NEW.organization_id;
 END IF;
 IF TG_OP='UPDATE' THEN
   needs_supervisor:=OLD.status='pending_review' AND NEW.status IN ('reviewed','draft');
 END IF;
 SELECT ctx.lab_id,ctx.open_project,ctx.reserved_method,ctx.supervisor_allowed
 INTO lab,open_project,reserved_method,supervisor_allowed
 FROM public.result_workflow_context_bound(row_sample,row_config,needs_supervisor) ctx;
 IF lab IS NULL THEN RAISE EXCEPTION 'Result workflow requires a laboratory user' USING ERRCODE='42501'; END IF;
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
    AND supervisor_allowed AND has_value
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
    (OLD.status='pending_review' AND supervisor_allowed)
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
