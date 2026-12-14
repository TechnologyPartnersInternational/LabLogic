-- #23: revision-bound matrix spike evidence, advisory only. No acceptance or release changes.
CREATE FUNCTION public.get_matrix_spike_qc_evidence(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_expected_paired_at timestamptz
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,native_value numeric,spike_value numeric,batch_id text,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $spike$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); child public.samples%ROWTYPE; native public.samples%ROWTYPE;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab
   AND s.sample_type='MS' AND s.qc_parent_sample_id IS NOT DISTINCT FROM _expected_parent
   AND s.qc_paired_at IS NOT DISTINCT FROM _expected_paired_at;
 IF NOT FOUND THEN RAISE EXCEPTION 'Matrix spike relationship revision changed; refresh and retry' USING ERRCODE='40001'; END IF;
 SELECT s.* INTO native FROM public.samples s WHERE s.id=child.qc_parent_sample_id AND s.organization_id=lab
   AND s.project_id=child.project_id AND s.matrix=child.matrix AND s.sample_type IN ('grab','composite');
 IF NOT FOUND THEN RAISE EXCEPTION 'An explicit comparable native sample is required' USING ERRCODE='23514'; END IF;
 RETURN QUERY
 WITH readings AS (
   SELECT r.sample_id,r.parameter_config_id AS cfg,r.batch_id AS batch,r.status,r.approved_at,
     a.metadata AS meta,a.analytical_value AS val,
     count(*) OVER (PARTITION BY r.sample_id,r.parameter_config_id) AS n
   FROM public.results r LEFT JOIN public.result_approval_snapshots a
     ON a.result_id=r.id AND a.organization_id=lab AND a.sample_id=r.sample_id
     AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.organization_id=lab AND r.sample_id IN (child.id,native.id)
 ), evidence AS (
   SELECT r.*, CASE WHEN r.status='approved' AND r.approved_at IS NOT NULL
      AND r.val->'is_calculated'='false'::jsonb AND r.val->'is_below_mdl'='false'::jsonb
      AND r.val->'qualifier'='null'::jsonb AND jsonb_typeof(r.val->'canonical_value')='number'
      AND jsonb_typeof(r.meta->'mdl')='number' AND jsonb_typeof(r.meta->'loq')='number'
      AND r.meta->>'matrix'=child.matrix::text AND r.meta->>'parameter_config_id'=r.cfg::text
      AND r.val->>'canonical_unit'=r.meta->>'canonical_unit'
      AND r.val->>'entered_unit'=r.meta->>'canonical_unit'
      AND (r.meta->>'canonical_unit') IN ('mg/L','µg/L','ug/L','mg/L as N','µg/L as N','ug/L as N')
      AND (r.val->>'entered_value') ~ '^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$'
      AND left(upper(btrim(coalesce(r.meta->>'method_code',''))),5)<>'CALC_'
     THEN CASE WHEN (r.meta->>'mdl')::numeric>=0 AND (r.meta->>'loq')::numeric>=(r.meta->>'mdl')::numeric
      AND (r.val->>'canonical_value')::numeric>=greatest((r.meta->>'mdl')::numeric,(r.meta->>'loq')::numeric,0)
      AND (r.val->>'canonical_value')::numeric<=9007199254740991
      AND (r.val->>'canonical_value')::numeric=(r.val->>'entered_value')::numeric
      THEN (r.val->>'canonical_value')::numeric END END AS measured
   FROM readings r WHERE r.n=1
 ), cfgs AS (SELECT DISTINCT r.cfg FROM readings r), pairs AS (
   SELECT k.cfg,coalesce(s.meta->>'parameter_name',n.meta->>'parameter_name',k.cfg::text) AS label,
     n.val->>'canonical_unit' AS basis,n.measured AS nv,s.measured AS sv,n.batch::text AS batch,
     CASE WHEN n.measured IS NULL OR s.measured IS NULL THEN 'Missing, ambiguous, censored or unsupported approved concentration'
       WHEN nullif(btrim(n.batch::text),'') IS NULL OR nullif(btrim(s.batch::text),'') IS NULL OR n.batch<>s.batch THEN 'Matching analytical batch not recorded'
       WHEN n.meta IS DISTINCT FROM s.meta OR n.val->>'canonical_unit' IS DISTINCT FROM s.val->>'canonical_unit' THEN 'Approval-time analytical configuration differs'
       ELSE 'Comparable quantified evidence; added concentration required' END AS note
   FROM cfgs k LEFT JOIN evidence n ON n.sample_id=native.id AND n.cfg=k.cfg
   LEFT JOIN evidence s ON s.sample_id=child.id AND s.cfg=k.cfg
 )
 SELECT p.cfg,p.label,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.basis END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.nv END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.sv END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.batch END,p.note
 FROM pairs p ORDER BY p.label,p.cfg;
END;
$spike$;
REVOKE ALL ON FUNCTION public.get_matrix_spike_qc_evidence(uuid,uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_matrix_spike_qc_evidence(uuid,uuid,uuid,uuid,timestamptz) TO authenticated;
