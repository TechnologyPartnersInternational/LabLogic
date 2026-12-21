-- #35 REV-08: bind the completeness statement to the project rows at the
-- moment of the selected review transition. The existing child-write lock
-- serializes membership/revision changes with this confirmation.
-- No new role grants, threshold policy, or automatic rejection rules.
CREATE FUNCTION public.lock_project_for_review_confirmation(
  _expected_actor uuid,_expected_lab uuid,_project_id uuid,_stage public.result_status
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $lock$
BEGIN
  IF auth.uid() IS NULL OR public.get_my_org_id() IS NULL
    OR auth.uid() IS DISTINCT FROM _expected_actor
    OR public.get_my_org_id() IS DISTINCT FROM _expected_lab
    OR _stage IS NULL OR _stage NOT IN ('pending_review','reviewed')
    OR NOT (CASE WHEN _stage='pending_review' THEN public.has_role(auth.uid(),'lab_supervisor')
                 ELSE public.has_role(auth.uid(),'qa_officer') END) THEN
    RAISE EXCEPTION 'Authorized review role required' USING ERRCODE='42501';
  END IF;
  IF pg_catalog.current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'Review confirmation requires read committed isolation' USING ERRCODE='25001';
  END IF;
  PERFORM 1 FROM public.projects p
    WHERE p.id=_project_id AND p.organization_id=_expected_lab
      AND p.status='active' AND p.results_issued_date IS NULL AND p.released_at IS NULL
    FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
END;
$lock$;
REVOKE ALL ON FUNCTION public.lock_project_for_review_confirmation(uuid,uuid,uuid,public.result_status) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.lock_project_for_review_confirmation(uuid,uuid,uuid,public.result_status) TO authenticated;

-- Invoker execution deliberately preserves result RLS and transition guards.
-- Compare typed values (including timestamptz) rather than JSON date strings.
-- EXCEPT ALL detects additions, removals, duplicate IDs and stale revisions.
CREATE FUNCTION public.approve_confirmed_review_for_actor(
  _expected_actor uuid,_expected_lab uuid,_project_id uuid,_stage public.result_status,
  _items jsonb,_snapshot jsonb
) RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $approve$
BEGIN
  PERFORM public.lock_project_for_review_confirmation(_expected_actor,_expected_lab,_project_id,_stage);
  IF jsonb_typeof(_snapshot) IS DISTINCT FROM 'object'
     OR jsonb_typeof(_snapshot->'samples') IS DISTINCT FROM 'array'
     OR jsonb_typeof(_snapshot->'results') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid review confirmation' USING ERRCODE='22023';
  END IF;
  IF EXISTS (
    WITH actual AS (
      SELECT s.id,s.status::text AS status,s.matrix::text AS matrix
      FROM public.samples s WHERE s.project_id=_project_id AND s.organization_id=_expected_lab
    ), expected AS (
      SELECT * FROM jsonb_to_recordset(_snapshot->'samples') AS x(id uuid,status text,matrix text)
    )
    (SELECT * FROM actual EXCEPT ALL SELECT * FROM expected)
    UNION ALL
    (SELECT * FROM expected EXCEPT ALL SELECT * FROM actual)
  ) OR EXISTS (
    WITH actual AS (
      SELECT r.id,r.sample_id,r.updated_at,r.status::text AS status,
        r.entered_value,r.entered_by,r.reviewed_by,r.parameter_config_id
      FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
      WHERE s.project_id=_project_id AND r.organization_id=_expected_lab
    ), expected AS (
      SELECT * FROM jsonb_to_recordset(_snapshot->'results') AS x(
        id uuid,sample_id uuid,updated_at timestamptz,status text,
        entered_value text,entered_by uuid,reviewed_by uuid,parameter_config_id uuid)
    )
    (SELECT * FROM actual EXCEPT ALL SELECT * FROM expected)
    UNION ALL
    (SELECT * FROM expected EXCEPT ALL SELECT * FROM actual)
  ) THEN
    RAISE EXCEPTION 'Review confirmation expired' USING ERRCODE='PT409';
  END IF;
  RETURN public.transition_review_results_for_actor(_expected_actor,_expected_lab,_project_id,_stage,'approve',_items);
END;
$approve$;
REVOKE ALL ON FUNCTION public.approve_confirmed_review_for_actor(uuid,uuid,uuid,public.result_status,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.approve_confirmed_review_for_actor(uuid,uuid,uuid,public.result_status,jsonb,jsonb) TO authenticated;
