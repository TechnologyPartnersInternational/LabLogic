-- #23: reviewer-only advisory evidence for field, trip and equipment blanks.
-- No universal blank limit or release criterion; use current measured approval snapshots.
CREATE FUNCTION public.get_blank_qc_evidence(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_type text
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,
 quantified_value numeric,mdl numeric,loq numeric,batch_id text,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $blank$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); blank public.samples%ROWTYPE;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 SELECT s.* INTO blank FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab
    AND s.sample_type IN ('FB','TB','EB') AND s.sample_type=_expected_type;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory blank unavailable or classification changed' USING ERRCODE='42501'; END IF;
 RETURN QUERY
 WITH readings AS (
   SELECT r.parameter_config_id AS cfg,r.batch_id AS batch,r.status,r.approved_at,
     a.metadata AS meta,a.analytical_value AS val,
     count(*) OVER (PARTITION BY r.parameter_config_id) AS n
   FROM public.results r LEFT JOIN public.result_approval_snapshots a
     ON a.result_id=r.id AND a.organization_id=lab AND a.sample_id=r.sample_id
     AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.organization_id=lab AND r.sample_id=blank.id
 ), unique_readings AS (
   SELECT r.*, CASE WHEN r.status='approved' AND r.approved_at IS NOT NULL
       AND r.val->'is_calculated'='false'::jsonb
       AND r.meta->>'matrix'=blank.matrix::text
       AND r.meta->>'parameter_config_id'=r.cfg::text
       AND nullif(btrim(r.val->>'canonical_unit'),'') IS NOT NULL
       AND r.val->>'canonical_unit'=r.meta->>'canonical_unit'
       AND jsonb_typeof(r.meta->'mdl')='number' AND jsonb_typeof(r.meta->'loq')='number'
     THEN CASE WHEN (r.meta->>'mdl')::numeric>=0 AND (r.meta->>'loq')::numeric>=(r.meta->>'mdl')::numeric THEN true ELSE false END
     ELSE false END AS valid_context
   FROM readings r WHERE r.n=1
 ), evidence AS (
   SELECT r.*, CASE WHEN r.valid_context AND r.val->'is_below_mdl'='false'::jsonb
       AND r.val->'qualifier'='null'::jsonb AND jsonb_typeof(r.val->'canonical_value')='number'
     THEN CASE WHEN (r.val->>'canonical_value')::numeric>=greatest((r.meta->>'mdl')::numeric,(r.meta->>'loq')::numeric,0)
       THEN (r.val->>'canonical_value')::numeric END END AS measured
   FROM unique_readings r
 ), cfgs AS (SELECT DISTINCT r.cfg FROM readings r)
 SELECT k.cfg,coalesce(e.meta->>'parameter_name',k.cfg::text),
   CASE WHEN e.valid_context THEN e.val->>'canonical_unit' END,e.measured,
   CASE WHEN e.valid_context THEN (e.meta->>'mdl')::numeric END,
   CASE WHEN e.valid_context THEN (e.meta->>'loq')::numeric END,
   CASE WHEN e.valid_context THEN nullif(btrim(e.batch::text),'') END,
   CASE WHEN e.cfg IS NULL THEN 'Ambiguous analytical records; not assessed'
        WHEN e.valid_context IS DISTINCT FROM true THEN 'Missing or unapproved measured evidence; not assessed'
        WHEN e.measured IS NULL THEN 'Censored or unquantified evidence; not assessed'
        WHEN nullif(btrim(e.batch::text),'') IS NULL THEN 'Analytical batch not recorded; not assessed'
        ELSE 'Not assessed: approved blank limit not configured' END
 FROM cfgs k LEFT JOIN evidence e ON e.cfg=k.cfg
 ORDER BY 2,k.cfg;
END;
$blank$;
REVOKE ALL ON FUNCTION public.get_blank_qc_evidence(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_blank_qc_evidence(uuid,uuid,uuid,text) TO authenticated;
