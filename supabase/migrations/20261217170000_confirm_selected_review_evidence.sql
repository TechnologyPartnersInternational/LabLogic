-- #35: bind the selected displayed evidence to the existing project-lock confirmation.
-- Additive upgrade; no role, scientific rule, or warning disposition changes.
CREATE OR REPLACE FUNCTION public.approve_confirmed_review_for_actor(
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
  -- Recorded flag creation and acknowledgement take the same parent lock.
  -- Re-read exactly the selected reviewer-visible evidence in bounded groups.
  -- Typed result revisions avoid differences in JSON timestamp formatting.
  IF jsonb_typeof(_items) IS DISTINCT FROM 'array'
     OR jsonb_typeof(_snapshot->'evidence') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Selected review evidence required' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(_items) NOT BETWEEN 1 AND 5000
     OR jsonb_array_length(_snapshot->'evidence')<>jsonb_array_length(_items) THEN
    RAISE EXCEPTION 'Review evidence selection changed' USING ERRCODE='PT409';
  END IF;
  IF EXISTS (
    WITH selected AS (
      SELECT x.id,(row_number() OVER(ORDER BY x.id)-1)/200 AS batch
      FROM jsonb_to_recordset(_items) AS x(id uuid)
    ), chunks AS (
      SELECT array_agg(id ORDER BY id) AS ids FROM selected GROUP BY batch
    ), actual AS (
      SELECT e.result_id,e.result_updated_at,e.analyst_name,e.flag_count,e.flags,e.proof
      FROM chunks c CROSS JOIN LATERAL
        public.review_result_evidence_for_actor(_expected_actor,_expected_lab,_project_id,c.ids) e
    ), expected AS (
      SELECT * FROM jsonb_to_recordset(_snapshot->'evidence') AS x(
        result_id uuid,result_updated_at timestamptz,analyst_name text,
        flag_count integer,flags jsonb,proof jsonb)
    )
    (SELECT * FROM actual EXCEPT ALL SELECT * FROM expected)
    UNION ALL
    (SELECT * FROM expected EXCEPT ALL SELECT * FROM actual)
  ) THEN
    RAISE EXCEPTION 'Review evidence changed since confirmation' USING ERRCODE='PT409';
  END IF;
  RETURN public.transition_review_results_for_actor(_expected_actor,_expected_lab,_project_id,_stage,'approve',_items);
END;
$approve$;
REVOKE ALL ON FUNCTION public.approve_confirmed_review_for_actor(uuid,uuid,uuid,public.result_status,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.approve_confirmed_review_for_actor(uuid,uuid,uuid,public.result_status,jsonb,jsonb) TO authenticated;
