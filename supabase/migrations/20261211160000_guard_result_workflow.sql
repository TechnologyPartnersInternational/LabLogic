-- LL-06 / LL-02: enforce ordinary authenticated result writes in the database.
-- No data backfill; legacy results remain readable. Administrative maintenance and
-- correction/release RPCs require separate reviewed designs.
CREATE FUNCTION public.result_department_role(_config uuid, _supervisor boolean)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public, pg_temp
AS $$
 SELECT EXISTS (
   SELECT 1 FROM public.parameter_configs c
   JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
   JOIN public.user_roles ur ON ur.organization_id=c.organization_id AND ur.user_id=auth.uid()
   WHERE c.id=_config AND c.organization_id=public.get_my_org_id()
   AND (CASE WHEN _supervisor THEN ur.role='lab_supervisor'
        ELSE ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst') END)
   AND (
     (p.department_id IS NOT NULL AND ur.department_id=p.department_id
       AND EXISTS (SELECT 1 FROM public.departments d WHERE d.id=p.department_id AND d.organization_id=c.organization_id))
     OR (p.department_id IS NULL AND ur.department_id IS NULL
       AND (ur.lab_section=p.lab_section OR (NOT _supervisor AND ur.lab_section IS NULL
         AND ur.role::text=p.lab_section::text || '_analyst')))
   )
 )
$$;
REVOKE EXECUTE ON FUNCTION public.result_department_role(uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.result_department_role(uuid,boolean) TO authenticated, service_role;

-- Analysts may read their assigned empty registration placeholders and claim
-- them on first entry; existing historical own-entry read policy is preserved.
CREATE POLICY "Assigned analysts read empty result placeholders" ON public.results
 FOR SELECT TO authenticated USING (
 organization_id=(SELECT public.get_my_org_id()) AND status='draft'
 AND nullif(btrim(entered_value),'') IS NULL AND canonical_value IS NULL
 AND public.result_department_role(parameter_config_id,false));

DROP POLICY "Update lab results by workflow" ON public.results;
CREATE POLICY "Update lab results by workflow" ON public.results
 FOR UPDATE TO authenticated USING (
 organization_id=(SELECT public.get_my_org_id()) AND (
   (status='draft' AND public.result_department_role(parameter_config_id,false)
      AND (entered_by=auth.uid() OR (nullif(btrim(entered_value),'') IS NULL AND canonical_value IS NULL)))
   OR (status='pending_review' AND public.result_department_role(parameter_config_id,true))
   OR (status='reviewed' AND (SELECT public.has_role(auth.uid(),'qa_officer')))
 ))
 WITH CHECK (organization_id=(SELECT public.get_my_org_id()));

CREATE FUNCTION public.guard_result_workflow()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp
AS $$
DECLARE
 actor uuid := auth.uid();
 lab uuid := public.get_my_org_id();
 row_sample uuid;
 row_config uuid;
 row_org uuid;
 open_project boolean;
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
 SELECT EXISTS (
   SELECT 1 FROM public.samples s JOIN public.projects p ON p.id=s.project_id AND p.organization_id=s.organization_id
   JOIN public.parameter_configs c ON c.id=row_config AND c.organization_id=s.organization_id
   JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=c.organization_id
   WHERE s.id=row_sample AND s.organization_id=lab AND s.status<>'released'
     AND p.results_issued_date IS NULL
 ) INTO open_project;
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
     OR NEW.is_calculated IS TRUE THEN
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
 IF OLD.status='approved' OR OLD.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Approved results require a controlled correction workflow' USING ERRCODE='42501';
 END IF;
 IF OLD.status='draft' AND NEW.status='draft' THEN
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
   NEW.approved_by:=actor; NEW.approved_at:=now();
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
REVOKE EXECUTE ON FUNCTION public.guard_result_workflow() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.guard_result_workflow() TO service_role;
CREATE TRIGGER guard_result_workflow BEFORE INSERT OR UPDATE OR DELETE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.guard_result_workflow();
