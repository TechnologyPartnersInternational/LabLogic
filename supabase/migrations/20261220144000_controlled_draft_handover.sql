-- #27 RES-14: controlled, revision-bound transfer of measured draft custody.
-- Existing recorded results are not rewritten or assigned automatically.
ALTER TABLE public.results ADD COLUMN draft_handover_history jsonb NOT NULL DEFAULT '[]'::jsonb
 CHECK (jsonb_typeof(draft_handover_history)='array');

-- A cleared, previously recorded draft is not a new registration placeholder.
ALTER POLICY "Assigned analysts read empty result placeholders" ON public.results
 USING (organization_id=(SELECT public.get_my_org_id()) AND status='draft'
 AND nullif(btrim(entered_value),'') IS NULL AND canonical_value IS NULL
 AND draft_edit_number=0 AND draft_handover_history='[]'::jsonb
 AND public.result_department_role(parameter_config_id,false));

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
 IF (to_jsonb(NEW)-ARRAY['status','updated_at','reviewed_by','reviewed_at','approved_by','approved_at','rejected_by','rejected_at','rejection_reason','submission_warning_explanation'])
    IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['status','updated_at','reviewed_by','reviewed_at','approved_by','approved_at','rejected_by','rejected_at','rejection_reason','submission_warning_explanation']) THEN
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


-- Internal scope helper; callers cannot use it to retrieve arbitrary records.
CREATE FUNCTION public.draft_handover_target(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,_result_id uuid,_expected_revision timestamptz)
RETURNS public.results LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $target$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); target public.results;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT EXISTS (SELECT 1 FROM public.departments d WHERE d.id=_department_id AND d.organization_id=lab AND d.is_active) THEN
   RAISE EXCEPTION 'Draft handover unavailable' USING ERRCODE='42501';
 END IF;
 SELECT r.* INTO target FROM public.results r
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id AND s.status<>'released'
 JOIN public.projects p ON p.id=s.project_id AND p.organization_id=lab AND p.status='active'
   AND p.results_issued_date IS NULL AND p.released_at IS NULL
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=lab
 JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=lab
 JOIN public.departments d ON d.id=_department_id AND d.organization_id=lab
 WHERE r.id=_result_id AND r.organization_id=lab AND r.status='draft' AND NOT r.is_calculated
   AND r.entered_by IS NOT NULL AND (nullif(btrim(r.entered_value),'') IS NOT NULL OR r.draft_edit_number>0)
   AND (a.department_id=d.id OR (a.department_id IS NULL AND replace(d.slug,'-','_')=a.lab_section::text))
   AND (public.is_admin(actor) OR public.result_department_role(r.parameter_config_id,true));
 IF NOT FOUND THEN RAISE EXCEPTION 'Draft handover unavailable' USING ERRCODE='42501'; END IF;
 IF target.updated_at IS DISTINCT FROM _expected_revision THEN
   RAISE EXCEPTION 'Draft changed; refresh before handover' USING ERRCODE='PT409';
 END IF;
 RETURN target;
END;
$target$;
REVOKE ALL ON FUNCTION public.draft_handover_target(uuid,uuid,uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.draft_handover_candidates_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,_result_id uuid,_expected_revision timestamptz)
RETURNS TABLE(id uuid,name text) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $choices$
DECLARE target public.results;
BEGIN
 target:=public.draft_handover_target(_expected_actor,_expected_lab,_project_id,_department_id,_result_id,_expected_revision);
 RETURN QUERY SELECT DISTINCT p.id,coalesce(nullif(btrim(p.full_name),''),p.id::text)
 FROM public.profiles p JOIN public.user_roles ur ON ur.user_id=p.id AND ur.organization_id=p.organization_id
 JOIN public.parameter_configs c ON c.id=target.parameter_config_id AND c.organization_id=p.organization_id
 JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=c.organization_id
 WHERE p.organization_id=target.organization_id AND p.deactivated_at IS NULL AND p.id<>target.entered_by
   AND ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst')
   AND ((a.department_id IS NOT NULL AND ur.department_id=a.department_id)
    OR (a.department_id IS NULL AND ur.department_id IS NULL
     AND (ur.lab_section=a.lab_section OR (ur.lab_section IS NULL AND ur.role::text=a.lab_section::text||'_analyst'))))
 ORDER BY 2,1;
END;
$choices$;
REVOKE ALL ON FUNCTION public.draft_handover_candidates_for_actor(uuid,uuid,uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.draft_handover_candidates_for_actor(uuid,uuid,uuid,uuid,uuid,timestamptz) TO authenticated;

CREATE FUNCTION public.transfer_draft_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,_result_id uuid,_expected_revision timestamptz,_recipient uuid,_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $transfer$
DECLARE target public.results; changed public.results; recipient_name text; prior_name text;
 reason text:=regexp_replace(coalesce(_reason,''),'^[[:space:]]+|[[:space:]]+$','','g');
 event jsonb;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Handover requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF length(reason) NOT BETWEEN 1 AND 2000 THEN
   RAISE EXCEPTION 'A handover reason is required' USING ERRCODE='23514';
 END IF;
 target:=public.draft_handover_target(_expected_actor,_expected_lab,_project_id,_department_id,_result_id,_expected_revision);
 -- Lock the recipient profile and qualifying role against concurrent offboarding.
 PERFORM 1 FROM public.profiles p JOIN public.user_roles ur ON ur.user_id=p.id AND ur.organization_id=p.organization_id
 JOIN public.parameter_configs c ON c.id=target.parameter_config_id AND c.organization_id=p.organization_id
 JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=c.organization_id
 WHERE p.id=_recipient AND p.organization_id=target.organization_id AND p.deactivated_at IS NULL AND p.id<>target.entered_by
 AND ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst')
 AND ((a.department_id IS NOT NULL AND ur.department_id=a.department_id)
  OR (a.department_id IS NULL AND ur.department_id IS NULL
   AND (ur.lab_section=a.lab_section OR (ur.lab_section IS NULL AND ur.role::text=a.lab_section::text||'_analyst'))))
 FOR SHARE OF p,ur;
 IF NOT FOUND THEN RAISE EXCEPTION 'Active assigned analyst required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(nullif(btrim(p.full_name),''),p.id::text) INTO recipient_name FROM public.profiles p WHERE p.id=_recipient AND p.organization_id=target.organization_id;
 SELECT coalesce(nullif(btrim(p.full_name),''),p.id::text) INTO prior_name FROM public.profiles p WHERE p.id=target.entered_by AND p.organization_id=target.organization_id;
 event:=jsonb_build_object('from_actor',target.entered_by,'from_name',coalesce(prior_name,target.entered_by::text),
   'to_actor',_recipient,'to_name',recipient_name,'authorized_by',auth.uid(),'reason',reason,
   'transferred_at',clock_timestamp(),'from_entered_at',target.entered_at,'source_revision',target.updated_at);
 -- Existing project/result guards and statement-level audit remain authoritative.
 UPDATE public.results r SET entered_by=_recipient,draft_handover_history=r.draft_handover_history||jsonb_build_array(event),updated_at=clock_timestamp()
 WHERE r.id=target.id AND r.organization_id=target.organization_id AND r.status='draft'
 AND r.entered_by=target.entered_by AND r.updated_at=_expected_revision
 RETURNING r.* INTO changed;
 IF NOT FOUND THEN RAISE EXCEPTION 'Draft changed; refresh before handover' USING ERRCODE='PT409'; END IF;
 RETURN jsonb_build_object('id',changed.id,'entered_by',changed.entered_by,'updated_at',changed.updated_at,'history',changed.draft_handover_history);
END;
$transfer$;
REVOKE ALL ON FUNCTION public.transfer_draft_for_actor(uuid,uuid,uuid,uuid,uuid,timestamptz,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.transfer_draft_for_actor(uuid,uuid,uuid,uuid,uuid,timestamptz,uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.capture_result_approval_snapshot()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $capture$
DECLARE
 actor uuid := auth.uid();
 lab uuid;
 actor_name text;
 expected_count bigint;
 inserted_count bigint;
BEGIN
 -- Offline fixtures and maintenance still cannot manufacture approval evidence.
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT count(*) INTO expected_count
 FROM approval_new n LEFT JOIN approval_old o ON o.id=n.id
 WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status;
 IF expected_count=0 THEN RETURN NULL; END IF;
 lab:=public.get_my_org_id();
 IF lab IS NULL OR NOT public.has_role(actor,'qa_officer'::public.lab_role)
 OR EXISTS (
   SELECT 1 FROM approval_new n LEFT JOIN approval_old o ON o.id=n.id
   WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status
     AND (o.id IS NULL OR n.organization_id IS DISTINCT FROM lab
          OR n.approved_by IS DISTINCT FROM actor OR n.approved_at IS NULL)
 ) THEN
   RAISE EXCEPTION 'Approval snapshot requires the actual laboratory QA approver'
     USING ERRCODE='42501';
 END IF;
 SELECT nullif(btrim(p.full_name),'') INTO actor_name
 FROM public.profiles p WHERE p.id=actor AND p.organization_id=lab;
 INSERT INTO public.result_approval_snapshots
  (result_id,organization_id,sample_id,approved_at,approved_by,approver_name,metadata,analytical_value)
 SELECT n.id,lab,n.sample_id,n.approved_at,actor,actor_name,
  jsonb_build_object(
    'parameter_config_id', c.id, 'parameter_id', p.id, 'method_id', m.id,
    'config_updated_at', c.updated_at, 'matrix', c.matrix,
    'canonical_unit', c.canonical_unit, 'mdl', c.mdl, 'loq', c.loq,
    'decimal_places', c.decimal_places, 'report_below_mdl_as', c.report_below_mdl_as,
    'parameter_name', p.name, 'parameter_abbr', p.abbreviation,
    'lab_section', p.lab_section, 'analyte_group', p.analyte_group,
    'method_code', m.code, 'method_name', m.name
  ),
  jsonb_build_object(
      'entered_value', n.entered_value, 'entered_unit', n.entered_unit,
      'canonical_value', n.canonical_value, 'canonical_unit', n.canonical_unit,
      'is_below_mdl', n.is_below_mdl, 'qualifier', n.qualifier,
      'is_calculated', n.is_calculated, 'calculation_provenance_id', n.calculation_provenance_id, 'entered_by', n.entered_by,
      'entered_at', n.entered_at, 'analysis_date', n.analysis_date, 'batch_id', n.batch_id, 'instrument_id', n.instrument_id, 'draft_edit_reason', n.draft_edit_reason, 'draft_edit_number', n.draft_edit_number, 'draft_handover_history', n.draft_handover_history, 'submission_warning_explanation', n.submission_warning_explanation, 'reviewed_by', n.reviewed_by,
      'reviewed_at', n.reviewed_at, 'revision_number', n.revision_number
    )
 FROM approval_new n JOIN approval_old o ON o.id=n.id
 JOIN public.parameter_configs c ON c.id=n.parameter_config_id AND c.organization_id=lab
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
 JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
 WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status;
 GET DIAGNOSTICS inserted_count=ROW_COUNT;
 -- A missing catalogue join must abort the entire approval, not silently
 -- produce partial snapshots. A duplicate key also aborts the statement.
 IF inserted_count<>expected_count THEN
   RAISE EXCEPTION 'Approval reporting metadata cannot be verified' USING ERRCODE='23514';
 END IF;
 RETURN NULL;
END;
$capture$;

-- Legacy generic updated_at uses transaction time. Advance transferred result
-- revisions monotonically, including subsequent edits in the same transaction.
CREATE FUNCTION public.advance_draft_handover_revision() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $revision$
BEGIN
 IF NEW.draft_handover_history<>'[]'::jsonb OR OLD.draft_handover_history<>'[]'::jsonb THEN
   NEW.updated_at:=greatest(clock_timestamp(),OLD.updated_at+interval '1 microsecond');
 END IF;
 RETURN NEW;
END;
$revision$;
REVOKE ALL ON FUNCTION public.advance_draft_handover_revision() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zzzzzzzz_advance_draft_handover_revision BEFORE UPDATE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.advance_draft_handover_revision();
