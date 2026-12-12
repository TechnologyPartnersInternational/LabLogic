-- LL-06 #37: controlled pre-release correction. No post-release amendment,
-- calculated-result invalidation or reassignment is authorized here.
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

CREATE FUNCTION public.reopen_approved_result(
  _project_id uuid, _result_id uuid, _expected_updated_at timestamptz,
  _expected_approved_at timestamptz, _reason text
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  project_row public.projects%ROWTYPE;
  target public.results%ROWTYPE;
  sample_row public.samples%ROWTYPE;
  reason text := btrim(_reason);
BEGIN
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'Correction requires read committed isolation' USING ERRCODE='25001';
  END IF;
  IF actor IS NULL OR lab IS NULL OR NOT public.has_role(actor,'qa_officer') THEN
    RAISE EXCEPTION 'Authorized QA role required' USING ERRCODE='42501';
  END IF;
  IF reason IS NULL OR reason='' OR length(reason)>2000 OR _expected_updated_at IS NULL OR _expected_approved_at IS NULL THEN
    RAISE EXCEPTION 'Correction reason and result versions required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO project_row FROM public.projects p
    WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  IF project_row.status IS DISTINCT FROM 'active' OR project_row.results_issued_date IS NOT NULL
     OR project_row.released_at IS NOT NULL THEN
    RAISE EXCEPTION 'Released or inactive project cannot be reopened' USING ERRCODE='42501';
  END IF;
  SELECT r.* INTO target FROM public.results r
    JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id
    WHERE r.id=_result_id AND r.organization_id=lab FOR UPDATE OF r;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory result access required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT sample_row FROM public.samples WHERE id=target.sample_id AND organization_id=lab;
  IF sample_row.status='released' OR target.is_calculated IS TRUE OR target.entered_by IS NULL
     OR target.entered_by=actor THEN
    RAISE EXCEPTION 'Result is not eligible for pre-release correction' USING ERRCODE='42501';
  END IF;
  IF target.status<>'approved' OR target.updated_at IS DISTINCT FROM _expected_updated_at
     OR target.approved_at IS DISTINCT FROM _expected_approved_at THEN
    RAISE EXCEPTION 'Approval changed; refresh before correction' USING ERRCODE='40001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=target.sample_id AND r.is_calculated IS TRUE) THEN
    RAISE EXCEPTION 'Calculated dependencies require controlled recalculation' USING ERRCODE='23514';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.parameter_configs c
    JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
    JOIN public.user_roles ur ON ur.organization_id=lab AND ur.user_id=target.entered_by
    JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
    WHERE c.id=target.parameter_config_id AND c.organization_id=lab
      AND ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst')
      AND ((p.department_id IS NOT NULL AND ur.department_id=p.department_id
            AND EXISTS (SELECT 1 FROM public.departments d WHERE d.id=p.department_id AND d.organization_id=lab))
        OR (p.department_id IS NULL AND ur.department_id IS NULL
            AND (ur.lab_section=p.lab_section OR (ur.lab_section IS NULL AND ur.role::text=p.lab_section::text||'_analyst'))))
  ) THEN
    RAISE EXCEPTION 'Original analyst is no longer assigned; controlled reassignment required' USING ERRCODE='23514';
  END IF;
  UPDATE public.results SET
    status='draft', previous_value=target.entered_value,
    revision_number=coalesce(target.revision_number,0)+1,
    revision_reason=reason, rejection_reason=reason, rejected_by=actor,
    rejected_at=clock_timestamp(), reviewed_by=NULL, reviewed_at=NULL, review_notes=NULL,
    approved_by=NULL, approved_at=NULL, approval_notes=NULL, updated_at=clock_timestamp()
    WHERE id=target.id AND organization_id=lab;
  UPDATE public.samples SET status='in_progress'
    WHERE id=sample_row.id AND organization_id=lab AND status='completed';
END;
$$;
REVOKE ALL ON FUNCTION public.reopen_approved_result(uuid,uuid,timestamptz,timestamptz,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.reopen_approved_result(uuid,uuid,timestamptz,timestamptz,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.notify_result_status_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  sample_label text;
  project_code text;
  dept uuid;
  section public.lab_section;
  lab uuid := NEW.organization_id;
BEGIN
  IF lab IS NULL THEN RETURN NEW; END IF;
  SELECT s.sample_id, p.code, a.department_id, a.lab_section
  INTO sample_label, project_code, dept, section
  FROM public.samples s
  JOIN public.projects p ON p.id=s.project_id AND p.organization_id=lab
  JOIN public.parameter_configs c ON c.id=NEW.parameter_config_id AND c.organization_id=lab
  JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=lab
  WHERE s.id=NEW.sample_id AND s.organization_id=lab;
  IF NOT FOUND THEN RETURN NEW; END IF;

  IF OLD.status='draft' AND NEW.status='pending_review' THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT DISTINCT ur.user_id,'Result awaiting review',
      'Sample '||sample_label||' in project '||project_code||' is awaiting review.',
      'info',NEW.entered_by,'result',NEW.id,'/review',lab
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
    WHERE ur.organization_id=lab AND ur.role='lab_supervisor' AND ur.user_id IS DISTINCT FROM NEW.entered_by
      AND ((dept IS NOT NULL AND ur.department_id=dept)
        OR (dept IS NULL AND ur.department_id IS NULL AND ur.lab_section=section));
  ELSIF OLD.status='pending_review' AND NEW.status='reviewed' THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT DISTINCT ur.user_id,'Result awaiting QA approval',
      'Sample '||sample_label||' in project '||project_code||' is awaiting QA approval.',
      'info',NEW.reviewed_by,'result',NEW.id,'/review',lab
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
    WHERE ur.organization_id=lab AND ur.role='qa_officer'
      AND ur.user_id IS DISTINCT FROM NEW.entered_by AND ur.user_id IS DISTINCT FROM NEW.reviewed_by;
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result Reviewed','Your result for sample '||sample_label||' has been reviewed.',
      'info',NEW.reviewed_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab;
  ELSIF OLD.status='reviewed' AND NEW.status='approved' THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result Approved','Your result for sample '||sample_label||' has been approved.',
      'success',NEW.approved_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab;
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT DISTINCT ur.user_id,'Result Approved',
      'Result for sample '||sample_label||' in project '||project_code||' has been approved.',
      'success',NEW.approved_by,'result',NEW.id,'/reports',lab
    FROM public.user_roles ur JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
    WHERE ur.organization_id=lab AND ur.role='admin'
      AND ur.user_id IS DISTINCT FROM NEW.approved_by AND ur.user_id IS DISTINCT FROM NEW.entered_by;
  ELSIF (NEW.status='draft' AND OLD.status IN ('pending_review','reviewed','approved') AND NEW.rejected_by IS NOT NULL)
      OR (NEW.status='rejected' AND OLD.status<>'rejected') THEN
    INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
    SELECT u.id,'Result returned for correction','Your result for sample '||sample_label||' was returned. Reason: '||coalesce(NEW.rejection_reason,'No reason provided'),
      'error',NEW.rejected_by,'result',NEW.id,'/results',lab
    FROM public.profiles u WHERE u.id=NEW.entered_by AND u.organization_id=lab;
  END IF;
  RETURN NEW;
END;
$$;

