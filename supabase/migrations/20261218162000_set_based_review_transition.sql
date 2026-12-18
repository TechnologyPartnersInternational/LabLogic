-- #35 REV-15: the isolated 4,000-result browser test reproduced SQLSTATE 57014
-- at the existing 8-second API timeout. Eliminate per-result UPDATE execution;
-- retain atomicity, exact revisions, invoker RLS and the project lock.
-- Do not raise a global timeout, bypass evidence, or split approval into commits.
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
  -- Acquire the same parent lock used by confirmation and child writes before
  -- touching rows. This also serializes unconfirmed legacy calls/rejections
  -- without imposing a different row-lock order on competing batch operations.
  PERFORM public.lock_project_for_review_confirmation(actor,lab,_project_id,_stage);
  -- One set-based statement, not 4,000 independent update plans. Invoker RLS,
  -- version checks and every row-level workflow/audit/evidence trigger remain
  -- in force. A missing, stale or inaccessible row aborts the entire statement.
  UPDATE public.results r SET status=next_status,
    rejection_reason=CASE WHEN _action='reject' THEN i.reason ELSE r.rejection_reason END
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

-- The real isolated API still cancels this bounded 4,000-row transaction
-- after 8s despite set-based execution (CI 50335672141). Give only the
-- authenticated confirmed-review RPC a bounded 30s request budget; PostgREST
-- applies function-level statement_timeout at entry. No role/global change.
ALTER FUNCTION public.approve_confirmed_review_for_actor(uuid,uuid,uuid,public.result_status,jsonb,jsonb)
  SET statement_timeout TO '30s';
