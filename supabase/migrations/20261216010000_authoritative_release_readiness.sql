-- #36/#38: one authoritative predicate for release counts and the final locked release.
-- No historical records are rewritten; this is a read-only aggregate plus the existing release gate.
CREATE FUNCTION public.project_release_evidence(_project_id uuid,_lab uuid)
RETURNS TABLE(total_samples bigint,completed_samples bigint,released_samples bigint,total_results bigint,approved_results bigint,all_approved boolean)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $evidence$
WITH sample_evidence AS (
 SELECT s.organization_id IS NOT DISTINCT FROM _lab AS own_sample,
        s.status='released' AS released,
        NOT (
          s.organization_id IS DISTINCT FROM _lab
         OR NOT EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=s.id)
         OR EXISTS (
           SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND (
             r.organization_id IS DISTINCT FROM _lab OR r.status<>'approved'
             OR nullif(btrim(r.entered_value),'') IS NULL
             OR (r.is_calculated IS NOT TRUE AND EXISTS (
                SELECT 1 FROM public.parameter_configs rc JOIN public.methods rm ON rm.id=rc.method_id AND rm.organization_id=_lab
                WHERE rc.id=r.parameter_config_id AND rc.organization_id=_lab AND upper(btrim(rm.code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2')))
             OR (r.is_calculated IS NOT TRUE AND EXISTS (
                SELECT 1 FROM public.result_approval_snapshots ap
                WHERE ap.result_id=r.id AND ap.organization_id=_lab AND ap.sample_id=r.sample_id
                  AND ap.approved_at=r.approved_at AND ap.approved_by=r.approved_by
                  AND upper(btrim(ap.metadata->>'method_code')) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2')))
             OR (r.is_calculated AND (NOT public.hardness_provenance_current(r.id,r.calculation_provenance_id,false)
               OR NOT EXISTS (SELECT 1 FROM public.result_calculation_provenance cp WHERE cp.id=r.calculation_provenance_id
                 AND cp.result_id=r.id AND cp.organization_id=_lab AND cp.sample_id=r.sample_id
                 AND cp.output_value=r.canonical_value AND cp.output_value::text=r.entered_value
                 AND cp.output_unit=r.canonical_unit AND cp.output_unit=r.entered_unit)))
             -- A status alone is insufficient. The exact current approval must
             -- already be usable as certificate evidence before locking the project.
             OR r.is_calculated IS NULL
             OR NOT EXISTS (
                SELECT 1 FROM public.result_approval_snapshots ap
                WHERE ap.result_id=r.id AND ap.organization_id=_lab AND ap.sample_id=r.sample_id
                  AND ap.approved_at=r.approved_at AND ap.approved_by=r.approved_by
                  AND nullif(btrim(ap.approver_name),'') IS NOT NULL
                  AND ap.analytical_value->>'revision_number' IS NOT DISTINCT FROM r.revision_number::text
                  AND ap.analytical_value->>'canonical_unit' IS NOT DISTINCT FROM r.canonical_unit
                  AND ap.analytical_value->>'entered_value' IS NOT DISTINCT FROM r.entered_value
                  AND ap.analytical_value->>'entered_unit' IS NOT DISTINCT FROM r.entered_unit
                  AND ap.analytical_value->'canonical_value' IS NOT DISTINCT FROM coalesce(to_jsonb(r.canonical_value),'null'::jsonb)
                  AND ap.analytical_value->>'qualifier' IS NOT DISTINCT FROM r.qualifier
                  AND ap.analytical_value->>'is_below_mdl' IS NOT DISTINCT FROM r.is_below_mdl::text
                  AND ap.analytical_value->>'is_calculated' IS NOT DISTINCT FROM r.is_calculated::text
                  AND (r.is_calculated IS NOT TRUE OR ap.analytical_value->>'calculation_provenance_id' IS NOT DISTINCT FROM r.calculation_provenance_id::text)
             )
             OR r.entered_by IS NULL OR r.reviewed_by IS NULL OR r.reviewed_at IS NULL
             OR r.approved_by IS NULL OR r.approved_at IS NULL
             OR r.entered_by=r.reviewed_by OR r.entered_by=r.approved_by OR r.reviewed_by=r.approved_by
             OR NOT EXISTS (
               SELECT 1 FROM public.parameter_configs c WHERE c.id=r.parameter_config_id AND c.organization_id=_lab AND c.matrix=s.matrix
             )
           )
         )
        ) AS eligible,
        (SELECT count(*) FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab) AS n_results,
        (SELECT count(*) FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab AND r.status='approved') AS n_approved
 FROM public.samples s WHERE s.project_id=_project_id
)
SELECT count(*) FILTER (WHERE own_sample),
       count(*) FILTER (WHERE own_sample AND eligible),
       count(*) FILTER (WHERE own_sample AND released),
       coalesce(sum(n_results) FILTER (WHERE own_sample),0)::bigint,
       coalesce(sum(n_approved) FILTER (WHERE own_sample),0)::bigint,
       count(*)>0 AND coalesce(bool_and(eligible),false)
FROM sample_evidence;
$evidence$;
REVOKE ALL ON FUNCTION public.project_release_evidence(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Aggregate evidence is restricted to the existing reporting roles in the
-- caller's own laboratory. No result values, foreign rows or additional write rights.
CREATE FUNCTION public.get_project_release_readiness_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $readiness$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); project_row public.projects%ROWTYPE; evidence record;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory reporting role required' USING ERRCODE='42501';
 END IF;
 SELECT p.* INTO project_row FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT evidence FROM public.project_release_evidence(_project_id,lab);
 RETURN to_jsonb(evidence)||jsonb_build_object(
   'actor_id',actor,'organization_id',lab,'project_id',_project_id,
   'is_ready_for_release',evidence.all_approved AND project_row.status='active'
     AND project_row.results_issued_date IS NULL AND project_row.released_at IS NULL);
END;
$readiness$;
REVOKE ALL ON FUNCTION public.get_project_release_readiness_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_project_release_readiness_for_actor(uuid,uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.release_project(_project_id uuid, _release_notes text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  released_time timestamptz;
  actor_name text;
  project_row public.projects%ROWTYPE;
BEGIN
  -- Under READ COMMITTED the queries after acquisition of the parent lock
  -- see child writes committed by the previous lock holder. Fail closed at
  -- snapshot isolation instead of accepting potentially stale results.
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'Release requires read committed isolation' USING ERRCODE='25001';
  END IF;
  IF actor IS NULL OR lab IS NULL OR NOT (
      public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)) THEN
    RAISE EXCEPTION 'Authorized laboratory release role required' USING ERRCODE='42501';
  END IF;
  SELECT p.* INTO project_row FROM public.projects p
    WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  IF project_row.status<>'active' OR project_row.results_issued_date IS NOT NULL
     OR project_row.released_at IS NOT NULL THEN
    RAISE EXCEPTION 'Only an unreleased active project can be released' USING ERRCODE='23514';
  END IF;
  IF (SELECT e.all_approved FROM public.project_release_evidence(_project_id,lab) e) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Every sample must have complete, independently approved laboratory results' USING ERRCODE='23514';
  END IF;
  SELECT nullif(btrim(p.full_name),'') INTO actor_name FROM public.profiles p
    WHERE p.id=actor AND p.organization_id=lab;
  IF actor_name IS NULL THEN
    RAISE EXCEPTION 'A named release officer is required before release' USING ERRCODE='23514';
  END IF;
  released_time:=clock_timestamp();
  -- Both writes and the existing audit triggers participate in this transaction.
  UPDATE public.samples SET status='released'
    WHERE project_id=_project_id AND status<>'released';
  UPDATE public.projects SET status='completed',
    results_issued_date=(released_time AT TIME ZONE 'Africa/Lagos')::date,
    released_at=released_time, released_by=actor, released_by_name=actor_name,
    release_notes=nullif(btrim(_release_notes),'')
    WHERE id=_project_id;
END;
$$;
