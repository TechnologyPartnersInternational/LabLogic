-- #35: repeat isolated 4,000-result review on a slower runner timed out.
-- The invoker workflow trigger made repeated identical tenant checks in the
-- sample/project/config/parameter/method joins. Resolve those two read-only
-- predicates together with an active authenticated identity and explicit tenant
-- joins. No result, role, or notification write is privileged by this helper.
CREATE FUNCTION public.result_workflow_context(_sample uuid,_config uuid)
RETURNS TABLE(open_project boolean,reserved_method boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $context$
DECLARE
 lab uuid := public.get_my_org_id();
 sample_project uuid;
 config_parameter uuid;
 config_method uuid;
BEGIN
 -- The first join-based implementation passed 1,408 assertions but the
 -- slow-runner profile spent 4.8s in 4,000 context calls. Avoid the generic
 -- multi-table join plan and repeated scanning of the larger sample table.
 -- Each lookup is constrained by its primary key and the active actor's lab.
 open_project:=false;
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
 PERFORM 1 FROM public.parameters a WHERE a.id=config_parameter AND a.organization_id=lab;
 IF NOT FOUND THEN RETURN NEXT; RETURN; END IF;
 open_project:=true;
 SELECT coalesce(upper(btrim(m.code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2'),false)
 INTO reserved_method FROM public.methods m WHERE m.id=config_method AND m.organization_id=lab;
 reserved_method:=coalesce(reserved_method,false);
 RETURN NEXT;
END;
$context$;
REVOKE ALL ON FUNCTION public.result_workflow_context(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.result_workflow_context(uuid,uuid) TO authenticated,service_role;

-- Preserve the existing invoker guard in full, changing only its context lookup
-- and the three equivalent reserved-method predicates. RLS, parent locking,
-- role checks, provenance, separation of duties and all evidence triggers stay.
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
   IF OLD.status<>'draft' OR nullif(btrim(OLD.entered_value),'') IS NOT NULL OR OLD.canonical_value IS NOT NULL THEN
     RAISE EXCEPTION 'Only empty draft placeholders may be deleted' USING ERRCODE='42501';
   END IF;
   RETURN OLD;
 END IF;
 has_value:=nullif(btrim(NEW.entered_value),'') IS NOT NULL;
 IF TG_OP='INSERT' THEN
   IF NEW.status<>'draft' OR NEW.entered_by IS DISTINCT FROM actor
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
         (nullif(btrim(OLD.entered_value),'') IS NOT NULL OR OLD.canonical_value IS NOT NULL))
     OR NEW.entered_by IS DISTINCT FROM actor
     OR (to_jsonb(NEW)-ARRAY['entered_value','entered_unit','canonical_value','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','analyst_notes','analysis_date','instrument_id','batch_id','updated_at'])
        IS DISTINCT FROM
        (to_jsonb(OLD)-ARRAY['entered_value','entered_unit','canonical_value','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','analyst_notes','analysis_date','instrument_id','batch_id','updated_at']) THEN
     RAISE EXCEPTION 'Only assigned analysts may edit their draft values or claim an empty placeholder' USING ERRCODE='42501';
   END IF;
   NEW.entered_at:=CASE WHEN has_value THEN now() ELSE NULL END;
   RETURN NEW;
 END IF;
 -- On a transition, permit only the current UI's status/actor/time/reason
 -- fields. All analytical inputs, keys, ownership and prior provenance freeze.
 IF (to_jsonb(NEW)-ARRAY['status','updated_at','reviewed_by','reviewed_at','approved_by','approved_at','rejected_by','rejected_at','rejection_reason'])
    IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['status','updated_at','reviewed_by','reviewed_at','approved_by','approved_at','rejected_by','rejected_at','rejection_reason']) THEN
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
 IF NEW.status<>'draft' THEN NEW.rejection_reason:=OLD.rejection_reason; END IF;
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
