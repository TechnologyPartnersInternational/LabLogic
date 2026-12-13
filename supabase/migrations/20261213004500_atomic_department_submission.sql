-- LL-06 #29 RES-20: version-bound submission of an analyst's own selected drafts.
-- RLS and the existing result workflow trigger remain authoritative.
CREATE FUNCTION public.submit_draft_results(_project_id uuid,_department_id uuid,_items jsonb)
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
   UPDATE public.results r SET status='pending_review'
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
