-- LL-04 / #27, #28: atomic measured draft entry with optimistic concurrency.
-- SECURITY INVOKER retains existing result RLS, department, audit and release guards.
CREATE FUNCTION public.save_draft_results(_project_id uuid, _updates jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  item jsonb;
  patch jsonb;
  target uuid;
  expected timestamptz;
  affected integer;
  saved integer := 0;
BEGIN
  IF actor IS NULL OR lab IS NULL THEN
    RAISE EXCEPTION 'Laboratory login required' USING ERRCODE='42501';
  END IF;
  IF _updates IS NULL OR jsonb_typeof(_updates) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid draft batch' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(_updates) NOT BETWEEN 1 AND 5000 THEN
    RAISE EXCEPTION 'Draft batch must contain 1 to 5000 results' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(_updates) e
    WHERE jsonb_typeof(e) IS DISTINCT FROM 'object'
      OR jsonb_typeof(e->'id') IS DISTINCT FROM 'string'
      OR jsonb_typeof(e->'expectedUpdatedAt') IS DISTINCT FROM 'string'
      OR jsonb_typeof(e->'patch') IS DISTINCT FROM 'object') THEN
    RAISE EXCEPTION 'Invalid draft batch item' USING ERRCODE='22023';
  END IF;
  IF (SELECT count(DISTINCT (e->>'id')::uuid) FROM jsonb_array_elements(_updates) e)
      <> jsonb_array_length(_updates) THEN
    RAISE EXCEPTION 'Duplicate result in draft batch' USING ERRCODE='22023';
  END IF;
  -- Consistent ordering; no partial commits. Any failed row aborts the RPC.
  FOR item IN SELECT e FROM jsonb_array_elements(_updates) e ORDER BY (e->>'id')::uuid LOOP
    target := (item->>'id')::uuid;
    expected := (item->>'expectedUpdatedAt')::timestamptz;
    patch := item->'patch';
    IF patch='{}'::jsonb OR EXISTS (SELECT 1 FROM jsonb_object_keys(patch) k
      WHERE k NOT IN ('entered_value','entered_unit','canonical_value','canonical_unit',
                      'qualifier','is_below_mdl','analyst_notes')) THEN
      RAISE EXCEPTION 'Unsupported draft change' USING ERRCODE='22023';
    END IF;
    UPDATE public.results r SET
      entered_value=CASE WHEN patch?'entered_value' THEN patch->>'entered_value' ELSE r.entered_value END,
      entered_unit=CASE WHEN patch?'entered_unit' THEN patch->>'entered_unit' ELSE r.entered_unit END,
      canonical_value=CASE WHEN patch?'canonical_value' THEN (patch->>'canonical_value')::numeric ELSE r.canonical_value END,
      canonical_unit=CASE WHEN patch?'canonical_unit' THEN patch->>'canonical_unit' ELSE r.canonical_unit END,
      qualifier=CASE WHEN patch?'qualifier' THEN patch->>'qualifier' ELSE r.qualifier END,
      is_below_mdl=CASE WHEN patch?'is_below_mdl' THEN (patch->>'is_below_mdl')::boolean ELSE r.is_below_mdl END,
      analyst_notes=CASE WHEN patch?'analyst_notes' THEN patch->>'analyst_notes' ELSE r.analyst_notes END,
      entered_by=CASE WHEN patch?'entered_value' THEN actor ELSE r.entered_by END,
      updated_at=clock_timestamp()
    WHERE r.id=target AND r.organization_id=lab AND r.status='draft'
      AND r.is_calculated IS NOT TRUE AND r.updated_at=expected
      AND EXISTS (SELECT 1 FROM public.samples s WHERE s.id=r.sample_id
        AND s.project_id=_project_id AND s.organization_id=lab);
    GET DIAGNOSTICS affected = ROW_COUNT;
    IF affected<>1 THEN
      RAISE EXCEPTION 'Draft batch conflict: a result changed or is not editable. No batch changes were committed.'
        USING ERRCODE='40001';
    END IF;
    saved:=saved+1;
  END LOOP;
  RETURN saved;
END;
$$;
REVOKE ALL ON FUNCTION public.save_draft_results(uuid,jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.save_draft_results(uuid,jsonb) TO authenticated;
