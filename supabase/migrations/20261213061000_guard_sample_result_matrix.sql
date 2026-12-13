-- #24/#33/#38: reject cross-matrix test assignments, including direct API
-- inserts, and prevent sample metadata edits from silently changing analytical
-- context. The existing project lock trigger runs first. No historical rows
-- or issued certificates are edited; invalid legacy active projects fail release.
CREATE FUNCTION public.guard_result_matrix_context()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE lab uuid:=public.get_my_org_id(); sample_matrix public.matrix_type; config_matrix public.matrix_type;
BEGIN
 IF auth.uid() IS NULL THEN
   -- Offline fixture/migration writes remain available; ordinary result guard
   -- independently refuses unauthenticated service API writes.
   RETURN NEW;
 END IF;
 IF lab IS NULL OR NEW.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Laboratory result context required' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Result context requires read committed isolation' USING ERRCODE='25001';
 END IF;
 SELECT s.matrix INTO sample_matrix FROM public.samples s WHERE s.id=NEW.sample_id AND s.organization_id=lab;
 -- The configuration integrity trigger takes FOR UPDATE before changing
 -- referenced fields, which conflicts with this key-share lock.
 SELECT c.matrix INTO config_matrix FROM public.parameter_configs c
 WHERE c.id=NEW.parameter_config_id AND c.organization_id=lab FOR KEY SHARE;
 IF sample_matrix IS NULL OR config_matrix IS DISTINCT FROM sample_matrix THEN
   RAISE EXCEPTION 'Assigned test matrix must match the physical sample matrix' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_result_matrix_context() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zz_guard_result_matrix_context BEFORE INSERT OR UPDATE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.guard_result_matrix_context();

CREATE FUNCTION public.guard_assigned_sample_matrix()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
BEGIN
 IF auth.uid() IS NULL THEN RETURN NEW; END IF;
 IF NEW.matrix IS DISTINCT FROM OLD.matrix THEN
   IF current_setting('transaction_isolation')<>'read committed' THEN
     RAISE EXCEPTION 'Sample context requires read committed isolation' USING ERRCODE='25001';
   END IF;
   IF EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=OLD.id) THEN
     RAISE EXCEPTION 'Assigned sample matrix requires controlled correction' USING ERRCODE='23514';
   END IF;
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_assigned_sample_matrix() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zz_guard_assigned_sample_matrix BEFORE UPDATE OF matrix ON public.samples
 FOR EACH ROW EXECUTE FUNCTION public.guard_assigned_sample_matrix();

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
  IF NOT EXISTS (SELECT 1 FROM public.samples s WHERE s.project_id=_project_id)
     OR EXISTS (
       SELECT 1 FROM public.samples s WHERE s.project_id=_project_id AND (
         s.organization_id IS DISTINCT FROM lab
         OR NOT EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=s.id)
         OR EXISTS (
           SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND (
             r.organization_id IS DISTINCT FROM lab OR r.status<>'approved'
             OR nullif(btrim(r.entered_value),'') IS NULL
             OR (r.is_calculated IS NOT TRUE AND EXISTS (
                SELECT 1 FROM public.parameter_configs rc JOIN public.methods rm ON rm.id=rc.method_id AND rm.organization_id=lab
                WHERE rc.id=r.parameter_config_id AND rc.organization_id=lab AND upper(btrim(rm.code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2')))
             OR (r.is_calculated IS NOT TRUE AND EXISTS (
                SELECT 1 FROM public.result_approval_snapshots ap
                WHERE ap.result_id=r.id AND ap.organization_id=lab AND ap.sample_id=r.sample_id
                  AND ap.approved_at=r.approved_at AND ap.approved_by=r.approved_by
                  AND upper(btrim(ap.metadata->>'method_code')) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2')))
             OR (r.is_calculated AND (NOT public.hardness_provenance_current(r.id,r.calculation_provenance_id,false)
               OR NOT EXISTS (SELECT 1 FROM public.result_calculation_provenance cp WHERE cp.id=r.calculation_provenance_id
                 AND cp.result_id=r.id AND cp.organization_id=lab AND cp.sample_id=r.sample_id
                 AND cp.output_value=r.canonical_value AND cp.output_value::text=r.entered_value
                 AND cp.output_unit=r.canonical_unit AND cp.output_unit=r.entered_unit)))
             OR r.entered_by IS NULL OR r.reviewed_by IS NULL OR r.reviewed_at IS NULL
             OR r.approved_by IS NULL OR r.approved_at IS NULL
             OR r.entered_by=r.reviewed_by OR r.entered_by=r.approved_by OR r.reviewed_by=r.approved_by
             OR NOT EXISTS (
               SELECT 1 FROM public.parameter_configs c WHERE c.id=r.parameter_config_id AND c.organization_id=lab AND c.matrix=s.matrix
             )
           )
         )
       )
     ) THEN
    RAISE EXCEPTION 'Every sample must have complete, independently approved laboratory results' USING ERRCODE='23514';
  END IF;
  SELECT nullif(btrim(p.full_name),'') INTO actor_name FROM public.profiles p
    WHERE p.id=actor AND p.organization_id=lab;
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

