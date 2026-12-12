-- LL-06 #35: atomic version-checked review and rejection. Existing RLS
-- and result workflow triggers remain authoritative; no privileged bypass.
CREATE FUNCTION public.transition_review_results(_project_id uuid, _stage public.result_status, _action text, _items jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  item jsonb;
  next_status public.result_status;
  affected integer;
  changed integer := 0;
BEGIN
  IF actor IS NULL OR lab IS NULL OR _stage IS NULL OR _stage NOT IN ('pending_review','reviewed')
    OR NOT (CASE WHEN _stage='pending_review' THEN public.has_role(actor,'lab_supervisor')
                 ELSE public.has_role(actor,'qa_officer') END) THEN
    RAISE EXCEPTION 'Authorized review role required' USING ERRCODE='42501';
  END IF;
  IF _action IS NULL OR _action NOT IN ('approve','reject') OR jsonb_typeof(_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid review batch' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(_items) NOT BETWEEN 1 AND 5000 THEN
    RAISE EXCEPTION 'Select 1 to 5000 results' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(_items) e
    WHERE jsonb_typeof(e) IS DISTINCT FROM 'object'
       OR jsonb_typeof(e->'id') IS DISTINCT FROM 'string'
       OR jsonb_typeof(e->'expectedUpdatedAt') IS DISTINCT FROM 'string'
       OR (_action='reject' AND (jsonb_typeof(e->'reason') IS DISTINCT FROM 'string' OR nullif(btrim(e->>'reason'),'') IS NULL))) THEN
    RAISE EXCEPTION 'Invalid review item' USING ERRCODE='22023';
  END IF;
  IF (SELECT count(DISTINCT (e->>'id')::uuid) FROM jsonb_array_elements(_items) e) <> jsonb_array_length(_items) THEN
    RAISE EXCEPTION 'Duplicate result in review batch' USING ERRCODE='22023';
  END IF;
  next_status := CASE WHEN _action='reject' THEN 'draft'::public.result_status
                      WHEN _stage='pending_review' THEN 'reviewed'::public.result_status ELSE 'approved'::public.result_status END;
  FOR item IN SELECT e FROM jsonb_array_elements(_items) e ORDER BY (e->>'id')::uuid LOOP
    UPDATE public.results r SET status=next_status,
      rejection_reason=CASE WHEN _action='reject' THEN item->>'reason' ELSE r.rejection_reason END
    WHERE r.id=(item->>'id')::uuid AND r.organization_id=lab AND r.status=_stage
      AND r.updated_at=(item->>'expectedUpdatedAt')::timestamptz
      AND EXISTS (SELECT 1 FROM public.samples s WHERE s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id);
    GET DIAGNOSTICS affected = ROW_COUNT;
    IF affected<>1 THEN
      RAISE EXCEPTION 'Review conflict: result changed or is not authorized. No batch changes committed.' USING ERRCODE='40001';
    END IF;
    changed:=changed+1;
  END LOOP;
  RETURN changed;
END;
$$;
REVOKE ALL ON FUNCTION public.transition_review_results(uuid,public.result_status,text,jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.transition_review_results(uuid,public.result_status,text,jsonb) TO authenticated;
