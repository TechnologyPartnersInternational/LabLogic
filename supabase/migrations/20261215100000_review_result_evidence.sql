-- #33/#35 REV-01: read-only, result-scoped reviewer evidence. No change to
-- workflow decisions, profile policies, validation acknowledgement or thresholds.
CREATE FUNCTION public.review_result_evidence_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_result_ids uuid[]
) RETURNS TABLE(result_id uuid,result_updated_at timestamptz,analyst_name text,
 flag_count integer,flags jsonb,proof jsonb)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $review$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
    OR lab IS DISTINCT FROM _expected_lab
    OR NOT (public.is_admin(actor) OR public.has_role(actor,'qa_officer')
      OR public.has_role(actor,'lab_supervisor'))
    OR NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab) THEN
   RAISE EXCEPTION 'Review evidence access denied' USING ERRCODE='42501';
 END IF;
 IF _result_ids IS NULL OR cardinality(_result_ids) NOT BETWEEN 1 AND 200
    OR (SELECT count(DISTINCT v) FROM unnest(_result_ids) v)<>cardinality(_result_ids) THEN
   RAISE EXCEPTION 'Invalid review evidence selection' USING ERRCODE='22023';
 END IF;
 RETURN QUERY SELECT r.id,r.updated_at,nullif(btrim(pr.full_name),''),
   (SELECT count(*)::integer FROM public.validation_errors ve WHERE ve.result_id=r.id AND ve.organization_id=lab),
   coalesce((SELECT jsonb_agg(jsonb_build_object('id',f.id,'code',f.error_code,'message',f.message,
       'severity',f.severity,'resolved',f.resolved,'reason',f.override_reason,'created_at',f.created_at)
       ORDER BY f.created_at DESC,f.id)
     FROM (SELECT ve.* FROM public.validation_errors ve
       WHERE ve.result_id=r.id AND ve.organization_id=lab ORDER BY ve.created_at DESC,ve.id LIMIT 20) f),'[]'::jsonb),
   CASE WHEN cp.id IS NULL THEN NULL ELSE jsonb_build_object(
     'id',cp.id,'rule_id',cp.rule_id,'formula_version',cp.formula_version,
     'calculated_at',cp.calculated_at,'output_value',cp.output_value::text,'output_unit',cp.output_unit,
     'inputs',(SELECT coalesce(jsonb_agg(jsonb_build_object(
       'result_id',i.entry->>'result_id','parameter',i.entry->'metadata'->>'parameter_name',
       'value',i.entry->'analytical_value'->>'canonical_value','unit',i.entry->'analytical_value'->>'canonical_unit',
       'approved_at',i.entry->>'approved_at') ORDER BY i.ordinal),'[]'::jsonb)
       FROM jsonb_array_elements(cp.input_snapshots) WITH ORDINALITY AS i(entry,ordinal)))
   END
 FROM public.results r
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id
 LEFT JOIN public.profiles pr ON pr.id=r.entered_by AND pr.organization_id=lab
 LEFT JOIN public.result_calculation_provenance cp ON cp.id=r.calculation_provenance_id
   AND cp.result_id=r.id AND cp.sample_id=r.sample_id AND cp.organization_id=lab
   AND r.is_calculated AND (r.entered_by=actor OR public.is_admin(actor)
     OR public.has_role(actor,'qa_officer') OR public.result_department_role(r.parameter_config_id,true))
 WHERE r.organization_id=lab AND r.id=ANY(_result_ids)
   AND r.status IN ('pending_review','reviewed','approved')
 ORDER BY r.id;
END;
$review$;
REVOKE ALL ON FUNCTION public.review_result_evidence_for_actor(uuid,uuid,uuid,uuid[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.review_result_evidence_for_actor(uuid,uuid,uuid,uuid[]) TO authenticated;
