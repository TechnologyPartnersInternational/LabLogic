-- VAL-06: acknowledge an existing recorded flag, not a recomputed scientific
-- advisory or a laboratory acceptance decision. No historical resolution is inferred.
ALTER TABLE public.validation_errors ADD COLUMN resolved_by_name text;
ALTER TABLE public.validation_errors ADD COLUMN resolved_result_updated_at timestamptz;
ALTER TABLE public.validation_errors ADD CONSTRAINT validation_resolution_evidence_complete CHECK (
 (resolved_by_name IS NULL AND resolved_result_updated_at IS NULL) OR
 (resolved IS TRUE AND resolved_by IS NOT NULL AND resolved_at IS NOT NULL
 AND nullif(btrim(override_reason),'') IS NOT NULL AND nullif(btrim(resolved_by_name),'') IS NOT NULL
 AND resolved_result_updated_at IS NOT NULL));
-- Existing flag creation remains available; ordinary clients may not fabricate
-- or rewrite resolution history. Only the accountable server action below may resolve.
REVOKE UPDATE, DELETE, TRUNCATE ON public.validation_errors FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.guard_validation_resolution()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $guard$
BEGIN
 IF current_user IN ('postgres','supabase_admin') THEN RETURN NEW; END IF;
 IF coalesce(NEW.resolved,false) OR NEW.resolved_by IS NOT NULL OR NEW.resolved_at IS NOT NULL
    OR NEW.override_reason IS NOT NULL OR NEW.resolved_by_name IS NOT NULL OR NEW.resolved_result_updated_at IS NOT NULL THEN
   RAISE EXCEPTION 'Use authorized recorded flag acknowledgement' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_validation_resolution() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_validation_resolution BEFORE INSERT ON public.validation_errors
 FOR EACH ROW EXECUTE FUNCTION public.guard_validation_resolution();
CREATE TRIGGER audit_validation_flag_changes AFTER INSERT OR UPDATE OR DELETE ON public.validation_errors
 FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
CREATE INDEX IF NOT EXISTS idx_validation_flags_lab_id ON public.validation_errors(organization_id,id);

CREATE FUNCTION public.read_recorded_validation_flags_for_actor(
 _expected_actor uuid,_expected_lab uuid,_after uuid DEFAULT NULL
) RETURNS TABLE(
 id uuid,actor_id uuid,organization_id uuid,project_id uuid,project_code text,sample_name text,parameter_name text,
 result_id uuid,result_updated_at timestamptz,code text,message text,severity text,created_at timestamptz,
 resolved boolean,reason text,resolved_by uuid,resolved_at timestamptz,resolved_by_name text,
 resolved_result_updated_at timestamptz,can_acknowledge boolean
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $read$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); qa boolean;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
    OR NOT (public.is_admin(actor) OR public.has_role(actor,'qa_officer')) THEN
   RAISE EXCEPTION 'Laboratory validation dashboard access required' USING ERRCODE='42501';
 END IF;
 qa:=public.has_role(actor,'qa_officer') AND EXISTS(SELECT 1 FROM public.profiles pr
    WHERE pr.id=actor AND pr.organization_id=lab AND nullif(btrim(pr.full_name),'') IS NOT NULL);
 RETURN QUERY SELECT v.id,actor,v.organization_id,p.id,p.code::text,s.sample_id::text,
   coalesce(a.name,'Parameter unavailable')::text,r.id,r.updated_at,v.error_code::text,v.message::text,v.severity::text,v.created_at,
   v.resolved,v.override_reason,v.resolved_by,v.resolved_at,v.resolved_by_name,v.resolved_result_updated_at,
   coalesce(qa AND r.status='reviewed' AND r.entered_by<>actor AND r.reviewed_by<>actor
     AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL
     AND s.status<>'released' AND v.resolved IS NOT TRUE AND v.override_reason IS NULL
     AND v.resolved_by IS NULL AND v.resolved_at IS NULL AND v.resolved_by_name IS NULL
     AND v.resolved_result_updated_at IS NULL,false)
 FROM public.validation_errors v
 JOIN public.results r ON r.id=v.result_id AND r.organization_id=lab
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
 JOIN public.projects p ON p.id=s.project_id AND p.organization_id=lab
 LEFT JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=lab
 LEFT JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=lab
 WHERE v.organization_id=lab AND (_after IS NULL OR v.id>_after)
 ORDER BY v.id LIMIT 51;
END;
$read$;
REVOKE ALL ON FUNCTION public.read_recorded_validation_flags_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_recorded_validation_flags_for_actor(uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION public.acknowledge_recorded_validation_flag_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_flag_id uuid,
 _expected_result_updated_at timestamptz,_reason text
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $ack$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); actor_name text;
 normalized_reason text:=regexp_replace(_reason,'^[[:space:]]+|[[:space:]]+$','','g');
 result_revision timestamptz; changed uuid;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Acknowledgement requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT public.has_role(actor,'qa_officer') THEN
   RAISE EXCEPTION 'Independent QA acknowledgement required' USING ERRCODE='42501';
 END IF;
 SELECT nullif(btrim(pr.full_name),'') INTO actor_name FROM public.profiles pr WHERE pr.id=actor AND pr.organization_id=lab;
 IF actor_name IS NULL THEN RAISE EXCEPTION 'Named QA acknowledgement required' USING ERRCODE='42501'; END IF;
 IF normalized_reason IS NULL OR length(normalized_reason) NOT BETWEEN 1 AND 500 OR _expected_result_updated_at IS NULL THEN
   RAISE EXCEPTION 'Recorded reason and result revision required' USING ERRCODE='22023';
 END IF;
 -- Reuse the parent lock that serializes analytical writes and release. Do
 -- not lock the result row after the parent; direct child writes lock it first.
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab
    AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unreleased laboratory project required' USING ERRCODE='42501'; END IF;
 SELECT r.updated_at INTO result_revision
 FROM public.validation_errors v JOIN public.results r ON r.id=v.result_id AND r.organization_id=lab
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id
 WHERE v.id=_flag_id AND v.organization_id=lab AND r.status='reviewed'
    AND r.entered_by<>actor AND r.reviewed_by<>actor AND s.status<>'released';
 IF NOT FOUND THEN RAISE EXCEPTION 'Independent reviewed result acknowledgement required' USING ERRCODE='42501'; END IF;
 IF result_revision IS DISTINCT FROM _expected_result_updated_at THEN
   RAISE EXCEPTION 'Result changed; reload recorded flag' USING ERRCODE='40001';
 END IF;
 UPDATE public.validation_errors v SET resolved=true,override_reason=normalized_reason,
   resolved_by=actor,resolved_at=clock_timestamp(),resolved_by_name=actor_name,resolved_result_updated_at=result_revision
 WHERE v.id=_flag_id AND v.organization_id=lab AND v.resolved IS NOT TRUE
   AND v.override_reason IS NULL AND v.resolved_by IS NULL AND v.resolved_at IS NULL
   AND v.resolved_by_name IS NULL AND v.resolved_result_updated_at IS NULL
 RETURNING v.id INTO changed;
 IF NOT FOUND THEN RAISE EXCEPTION 'Recorded flag already acknowledged or has legacy resolution evidence' USING ERRCODE='40001'; END IF;
 RETURN changed;
END;
$ack$;
REVOKE ALL ON FUNCTION public.acknowledge_recorded_validation_flag_for_actor(uuid,uuid,uuid,uuid,timestamptz,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.acknowledge_recorded_validation_flag_for_actor(uuid,uuid,uuid,uuid,timestamptz,text) TO authenticated;

-- Return the same stored resolution evidence to the existing review workflow.
-- #33/#35 REV-01: read-only, result-scoped reviewer evidence. No change to
-- workflow decisions, profile policies, validation acknowledgement or thresholds.
CREATE OR REPLACE FUNCTION public.review_result_evidence_for_actor(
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
       'severity',f.severity,'resolved',f.resolved,'reason',f.override_reason,'created_at',f.created_at,
       'resolved_by',f.resolved_by,'resolved_at',f.resolved_at,'resolved_by_name',f.resolved_by_name,
       'resolved_result_updated_at',f.resolved_result_updated_at)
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
