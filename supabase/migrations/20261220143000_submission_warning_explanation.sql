-- #29 RES-18: exact recorded warning explanation at the submission boundary.
-- Client scientific warning evidence is distinct from server-recorded flags.
ALTER TABLE public.results ADD COLUMN submission_warning_explanation jsonb;
CREATE INDEX IF NOT EXISTS idx_submission_open_warnings ON public.validation_errors(organization_id,result_id,id)
 WHERE severity='warning' AND resolved IS NOT TRUE;

CREATE FUNCTION public.read_draft_submission_warnings_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,_result_ids uuid[]
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $read$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); legacy_section text; answer jsonb; found_count integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR _result_ids IS NULL OR cardinality(_result_ids) NOT BETWEEN 1 AND 5000
   OR (SELECT count(DISTINCT v) FROM unnest(_result_ids) v)<>cardinality(_result_ids) THEN
   RAISE EXCEPTION 'Draft warning selection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT replace(d.slug,'-','_') INTO legacy_section FROM public.departments d
 WHERE d.id=_department_id AND d.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Draft warning selection unavailable' USING ERRCODE='42501'; END IF;
 SELECT count(*)::integer,jsonb_object_agg(r.id,coalesce((
   SELECT jsonb_agg(jsonb_build_object('id',v.id,'code',v.error_code,'message',v.message) ORDER BY v.id)
   FROM public.validation_errors v WHERE v.organization_id=lab AND v.result_id=r.id
    AND v.severity='warning' AND v.resolved IS NOT TRUE),'[]'::jsonb))
 INTO found_count,answer
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id
 JOIN public.projects p ON p.id=s.project_id AND p.organization_id=lab AND p.status='active'
   AND p.released_at IS NULL AND p.results_issued_date IS NULL
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=lab
 JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=lab
 WHERE r.id=ANY(_result_ids) AND r.organization_id=lab AND r.status='draft' AND r.entered_by=actor
   AND nullif(btrim(r.entered_value),'') IS NOT NULL AND public.result_department_role(r.parameter_config_id,false)
   AND s.status<>'released' AND (a.department_id=_department_id OR
    (a.department_id IS NULL AND legacy_section IN ('wet_chemistry','instrumentation','microbiology') AND a.lab_section::text=legacy_section));
 IF found_count<>cardinality(_result_ids) THEN
   RAISE EXCEPTION 'Draft warning selection unavailable' USING ERRCODE='42501';
 END IF;
 RETURN answer;
END;
$read$;
REVOKE ALL ON FUNCTION public.read_draft_submission_warnings_for_actor(uuid,uuid,uuid,uuid,uuid[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_draft_submission_warnings_for_actor(uuid,uuid,uuid,uuid,uuid[]) TO authenticated;

-- The existing invoker workflow and project child-write locks run first.
-- The latest explanation is replaced only at submission; audit retains prior revisions.
CREATE FUNCTION public.guard_submission_warning_explanation() RETURNS trigger
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $guard$
DECLARE actor uuid:=auth.uid(); lab uuid; flags jsonb; flag_ids jsonb; supplied jsonb; supplied_ids jsonb;
 reason text; advisories jsonb;
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.submission_warning_explanation IS NOT NULL THEN
     RAISE EXCEPTION 'Submission warning evidence is server recorded' USING ERRCODE='42501';
   END IF;
   RETURN NEW;
 END IF;
 IF OLD.status<>'draft' OR NEW.status<>'pending_review' THEN
   IF NEW.submission_warning_explanation IS DISTINCT FROM OLD.submission_warning_explanation THEN
     RAISE EXCEPTION 'Submission warning evidence is immutable outside submission' USING ERRCODE='42501';
   END IF;
   RETURN NEW;
 END IF;
 IF actor IS NULL AND session_user IN ('postgres','supabase_admin')
    AND current_setting('role',true) IN ('none','postgres','supabase_admin') THEN RETURN NEW; END IF;
 lab:=public.get_my_org_id();
 IF actor IS NULL OR lab IS NULL OR OLD.organization_id IS DISTINCT FROM lab OR OLD.entered_by IS DISTINCT FROM actor
    OR NOT public.result_department_role(OLD.parameter_config_id,false) THEN
   RAISE EXCEPTION 'Assigned analyst required for warning explanation' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Submission requires read committed isolation' USING ERRCODE='25001';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',v.id,'code',v.error_code,'message',v.message) ORDER BY v.id),'[]'::jsonb),
   coalesce(jsonb_agg(v.id ORDER BY v.id),'[]'::jsonb)
 INTO flags,flag_ids FROM public.validation_errors v WHERE v.organization_id=lab AND v.result_id=OLD.id
   AND v.severity='warning' AND v.resolved IS NOT TRUE;
 supplied:=NEW.submission_warning_explanation;
 IF supplied IS NULL OR supplied='null'::jsonb OR supplied IS NOT DISTINCT FROM OLD.submission_warning_explanation THEN
   IF jsonb_array_length(flags)>0 THEN RAISE EXCEPTION 'Explain unresolved warnings before submitting' USING ERRCODE='23514'; END IF;
   NEW.submission_warning_explanation:=NULL; RETURN NEW;
 END IF;
 IF jsonb_typeof(supplied) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Invalid warning explanation' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(supplied) k WHERE k NOT IN ('reason','flagIds','advisories','sourceRevision'))
   OR jsonb_typeof(supplied->'reason') IS DISTINCT FROM 'string'
   OR jsonb_typeof(supplied->'sourceRevision') IS DISTINCT FROM 'string'
   OR jsonb_typeof(supplied->'flagIds') IS DISTINCT FROM 'array'
   OR jsonb_typeof(supplied->'advisories') IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Invalid warning explanation' USING ERRCODE='22023';
 END IF;
 reason:=regexp_replace(supplied->>'reason','^[[:space:]]+|[[:space:]]+$','','g');
 advisories:=supplied->'advisories';
 IF length(reason) NOT BETWEEN 1 AND 2000 OR jsonb_array_length(advisories)>100
   OR EXISTS(SELECT 1 FROM jsonb_array_elements(advisories) v WHERE jsonb_typeof(v)<>'string'
        OR length(v#>>'{}') NOT BETWEEN 1 AND 2000)
   OR EXISTS(SELECT 1 FROM jsonb_array_elements(supplied->'flagIds') v WHERE jsonb_typeof(v)<>'string') THEN
   RAISE EXCEPTION 'Invalid warning explanation' USING ERRCODE='22023';
 END IF;
 SELECT coalesce(jsonb_agg(v ORDER BY v#>>'{}'),'[]'::jsonb) INTO supplied_ids
 FROM jsonb_array_elements(supplied->'flagIds') v;
 IF (supplied->>'sourceRevision')::timestamptz IS DISTINCT FROM OLD.updated_at OR supplied_ids IS DISTINCT FROM flag_ids THEN
   RAISE EXCEPTION 'Draft warnings changed; refresh and explain the current selection' USING ERRCODE='40001';
 END IF;
 IF jsonb_array_length(flags)=0 AND jsonb_array_length(advisories)=0 THEN
   RAISE EXCEPTION 'No warning supplied for explanation' USING ERRCODE='22023';
 END IF;
 NEW.submission_warning_explanation:=jsonb_build_object('reason',reason,'flags',flags,'advisories',advisories,
   'actorId',actor,'sourceRevision',OLD.updated_at,'recordedAt',clock_timestamp());
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_submission_warning_explanation() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zzzzzzz_guard_submission_warning_explanation BEFORE INSERT OR UPDATE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.guard_submission_warning_explanation();

-- LL-06 #29 RES-20: version-bound submission of an analyst's own selected drafts.
-- RLS and the existing result workflow trigger remain authoritative.
CREATE OR REPLACE FUNCTION public.submit_draft_results(_project_id uuid,_department_id uuid,_items jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $$
DECLARE
 actor uuid:=auth.uid();
 lab uuid:=public.get_my_org_id();
 legacy_section text;
 item jsonb;
 affected integer;
 submitted integer:=0;
BEGIN
 IF actor IS NULL OR lab IS NULL OR _project_id IS NULL OR _department_id IS NULL THEN
   RAISE EXCEPTION 'Laboratory and department login required' USING ERRCODE='42501';
 END IF;
 SELECT replace(d.slug,'-','_') INTO legacy_section FROM public.departments d
 WHERE d.id=_department_id AND d.organization_id=lab;
 IF NOT FOUND THEN
   RAISE EXCEPTION 'Laboratory department unavailable' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(_items) IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Invalid submission batch' USING ERRCODE='22023';
 END IF;
 IF jsonb_array_length(_items) NOT BETWEEN 1 AND 5000 THEN
   RAISE EXCEPTION 'Select 1 to 5000 drafts' USING ERRCODE='22023';
 END IF;
 IF EXISTS (SELECT 1 FROM jsonb_array_elements(_items) e WHERE
     jsonb_typeof(e) IS DISTINCT FROM 'object'
     OR jsonb_typeof(e->'id') IS DISTINCT FROM 'string'
     OR jsonb_typeof(e->'expectedUpdatedAt') IS DISTINCT FROM 'string') THEN
   RAISE EXCEPTION 'Invalid submission item' USING ERRCODE='22023';
 END IF;
 IF (SELECT count(DISTINCT (e->>'id')::uuid) FROM jsonb_array_elements(_items) e)<>jsonb_array_length(_items) THEN
   RAISE EXCEPTION 'Duplicate submission result' USING ERRCODE='22023';
 END IF;
 FOR item IN SELECT e FROM jsonb_array_elements(_items) e ORDER BY (e->>'id')::uuid LOOP
   UPDATE public.results r SET status='pending_review', submission_warning_explanation=item->'warningExplanation'
   WHERE r.id=(item->>'id')::uuid AND r.organization_id=lab
     AND r.status='draft' AND r.entered_by=actor AND nullif(btrim(r.entered_value),'') IS NOT NULL
     AND r.updated_at=(item->>'expectedUpdatedAt')::timestamptz
     AND EXISTS (SELECT 1 FROM public.samples s
       WHERE s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id)
     AND EXISTS (SELECT 1 FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
       WHERE c.id=r.parameter_config_id AND c.organization_id=lab AND
         (p.department_id=_department_id OR (p.department_id IS NULL AND legacy_section IN ('wet_chemistry','instrumentation','microbiology')
           AND p.lab_section::text=legacy_section)));
   GET DIAGNOSTICS affected=ROW_COUNT;
   IF affected<>1 THEN
     RAISE EXCEPTION 'Submission conflict: a draft changed or is not yours. No submission changes committed.' USING ERRCODE='40001';
   END IF;
   submitted:=submitted+1;
 END LOOP;
 RETURN submitted;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_draft_results(uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.submit_draft_results(uuid,uuid,jsonb) TO authenticated;
