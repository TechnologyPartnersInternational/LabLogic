-- #29 RES-23: explicit commencement per sample/department; no backdated
-- commencement, global project date change, or analytical result mutation.
-- The existing sample audit and archive routes retain this metadata.
ALTER TABLE public.samples ADD COLUMN department_analysis_starts jsonb NOT NULL DEFAULT '{}'::jsonb
 CHECK (jsonb_typeof(department_analysis_starts)='object');
CREATE FUNCTION public.guard_department_analysis_starts()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $guard$
BEGIN
 IF current_user IN ('postgres','supabase_admin') THEN RETURN NEW; END IF;
 IF TG_OP='INSERT' THEN
   IF NEW.department_analysis_starts IS DISTINCT FROM '{}'::jsonb THEN
     RAISE EXCEPTION 'Use authorized department commencement' USING ERRCODE='42501';
   END IF;
 ELSIF NEW.department_analysis_starts IS DISTINCT FROM OLD.department_analysis_starts THEN
   RAISE EXCEPTION 'Department commencement history cannot be edited' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_department_analysis_starts() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_department_analysis_starts BEFORE INSERT OR UPDATE ON public.samples
 FOR EACH ROW EXECUTE FUNCTION public.guard_department_analysis_starts();

CREATE FUNCTION public.department_analysis_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $read$
DECLARE
 actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
 project_row public.projects%ROWTYPE; assignment_manifest jsonb; payload jsonb;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
 OR NOT EXISTS (SELECT 1 FROM public.departments d JOIN public.user_roles u ON u.organization_id=d.organization_id
   WHERE d.id=_department_id AND d.organization_id=lab AND d.is_active AND u.user_id=actor
     AND (u.role='admin' OR (u.role='lab_supervisor' AND u.department_id=d.id))) THEN
   RAISE EXCEPTION 'Authorized department supervisor or administrator required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO project_row FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Project unavailable' USING ERRCODE='42501'; END IF;
 -- Same bounded and consistency-checked assignments as the departmental work order.
 assignment_manifest:=public.department_work_order_for_actor(actor,lab,_project_id,_department_id);
 WITH assigned AS (
   SELECT (x->>'sample_id')::uuid sample_id,(x->>'config_id')::uuid config_id
   FROM jsonb_array_elements(assignment_manifest->'assignments') x
 ), dept_state AS (
   SELECT s.id,s.sample_id,s.status,
     s.department_analysis_starts->(_department_id::text)->>'started_at' started_at,
     bool_and(r.status='approved') all_approved,
     bool_or(r.status<>'draft' OR nullif(btrim(r.entered_value),'') IS NOT NULL OR r.canonical_value IS NOT NULL) has_activity
   FROM assigned a JOIN public.samples s ON s.id=a.sample_id AND s.organization_id=lab AND s.project_id=_project_id
   JOIN public.results r ON r.sample_id=s.id AND r.parameter_config_id=a.config_id AND r.organization_id=lab
   GROUP BY s.id,s.sample_id,s.status,s.department_analysis_starts
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'sample_id',d.id,'lab_id',d.sample_id,'started_at',d.started_at,
   'state',CASE
    WHEN project_row.status<>'active' OR project_row.released_at IS NOT NULL
      OR project_row.results_issued_date IS NOT NULL OR d.status IN ('released','completed') THEN 'closed'
    WHEN d.all_approved THEN 'complete'
    WHEN d.started_at IS NOT NULL THEN 'recorded'
    WHEN d.has_activity THEN 'underway_unrecorded'
    ELSE 'ready' END
 ) ORDER BY d.sample_id,d.id),'[]'::jsonb) INTO payload FROM dept_state d;
 RETURN jsonb_build_object('actor_id',actor,'organization_id',lab,'project_id',_project_id,
   'department_id',_department_id,'samples',payload);
END;
$read$;
REVOKE ALL ON FUNCTION public.department_analysis_for_actor(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.department_analysis_for_actor(uuid,uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION public.start_department_analysis_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,_expected_sample_ids uuid[]
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $start$
DECLARE
 actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); snapshot jsonb;
 eligible uuid[]; expected uuid[]; started timestamptz; changed integer;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Commencement requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
 OR NOT EXISTS (SELECT 1 FROM public.departments d JOIN public.user_roles u ON u.organization_id=d.organization_id
   WHERE d.id=_department_id AND d.organization_id=lab AND d.is_active AND u.user_id=actor
     AND (u.role='admin' OR (u.role='lab_supervisor' AND u.department_id=d.id))) THEN
   RAISE EXCEPTION 'Authorized department supervisor or administrator required' USING ERRCODE='42501';
 END IF;
 IF _expected_sample_ids IS NULL OR cardinality(_expected_sample_ids) NOT BETWEEN 1 AND 10000
   OR array_ndims(_expected_sample_ids)<>1
   OR (SELECT count(DISTINCT x) FROM unnest(_expected_sample_ids) x)<>cardinality(_expected_sample_ids) THEN
   RAISE EXCEPTION 'Invalid commencement selection' USING ERRCODE='22023';
 END IF;
 SELECT array_agg(x ORDER BY x) INTO expected FROM unnest(_expected_sample_ids) x;
 -- Serialize with child writes and release; re-read the eligibility set after lock.
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab
   AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unreleased active project required' USING ERRCODE='42501'; END IF;
 snapshot:=public.department_analysis_for_actor(actor,lab,_project_id,_department_id);
 SELECT coalesce(array_agg((x->>'sample_id')::uuid ORDER BY (x->>'sample_id')::uuid),'{}'::uuid[])
   INTO eligible FROM jsonb_array_elements(snapshot->'samples') x WHERE x->>'state'='ready';
 IF eligible IS DISTINCT FROM expected THEN
   RAISE EXCEPTION 'Department commencement selection changed; refresh before starting' USING ERRCODE='40001';
 END IF;
 started:=clock_timestamp();
 UPDATE public.samples s SET
   department_analysis_starts=s.department_analysis_starts||jsonb_build_object(_department_id::text,
     jsonb_build_object('started_at',started,'started_by',actor)),
   status=CASE WHEN s.status='received' THEN 'in_progress'::public.sample_status ELSE s.status END
 WHERE s.id=ANY(expected) AND s.organization_id=lab AND s.project_id=_project_id
   AND s.status IN ('received','in_progress') AND NOT (s.department_analysis_starts ? _department_id::text);
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed<>cardinality(expected) THEN
   RAISE EXCEPTION 'Commencement selection changed; no samples started' USING ERRCODE='40001';
 END IF;
 RETURN public.department_analysis_for_actor(actor,lab,_project_id,_department_id);
END;
$start$;
REVOKE ALL ON FUNCTION public.start_department_analysis_for_actor(uuid,uuid,uuid,uuid,uuid[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.start_department_analysis_for_actor(uuid,uuid,uuid,uuid,uuid[]) TO authenticated;
