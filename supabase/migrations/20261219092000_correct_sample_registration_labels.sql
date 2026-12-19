-- #24 SMP-11: version-bound correction of registration labels before analysis.
-- Do not change physical identity, matrix, analytical values, dates or QC relationships.
CREATE FUNCTION public.guard_sample_registration_labels()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE lab uuid:=public.get_my_org_id(); actor uuid:=auth.uid();
BEGIN
 IF ROW(NEW.field_id,NEW.location,NEW.depth) IS NOT DISTINCT FROM ROW(OLD.field_id,OLD.location,OLD.depth)
    OR actor IS NULL THEN RETURN NEW; END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Sample correction requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF lab IS NULL OR OLD.organization_id IS DISTINCT FROM lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false)
   OR NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.id=OLD.project_id AND p.organization_id=lab
     AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL) THEN
   RAISE EXCEPTION 'Active laboratory registration access required' USING ERRCODE='42501';
 END IF;
 IF OLD.status<>'received' OR NEW.status IS DISTINCT FROM OLD.status
   -- Removing a pair does not erase the child's retained pairing metadata
   -- or the former native sample's historical relationship.
   OR OLD.qc_parent_sample_id IS NOT NULL OR OLD.qc_pair_reason IS NOT NULL
   OR OLD.qc_paired_by IS NOT NULL OR OLD.qc_paired_at IS NOT NULL
   OR NEW.qc_parent_sample_id IS NOT NULL OR NEW.qc_pair_reason IS NOT NULL
   OR NEW.qc_paired_by IS NOT NULL OR NEW.qc_paired_at IS NOT NULL
   OR EXISTS (SELECT 1 FROM public.samples s WHERE s.organization_id=lab AND s.qc_parent_sample_id=OLD.id)
   OR EXISTS (SELECT 1 FROM public.audit_logs a WHERE a.organization_id=lab
       AND a.entity_type='samples' AND (
         a.previous_value->>'qc_parent_sample_id'=OLD.id::text
         OR a.new_value->>'qc_parent_sample_id'=OLD.id::text
         OR (a.entity_id=OLD.id AND (
           a.previous_value->>'qc_parent_sample_id' IS NOT NULL OR a.new_value->>'qc_parent_sample_id' IS NOT NULL
           OR a.previous_value->>'qc_pair_reason' IS NOT NULL OR a.new_value->>'qc_pair_reason' IS NOT NULL
           OR a.previous_value->>'qc_paired_by' IS NOT NULL OR a.new_value->>'qc_paired_by' IS NOT NULL
           OR a.previous_value->>'qc_paired_at' IS NOT NULL OR a.new_value->>'qc_paired_at' IS NOT NULL
         ))
       ))
   OR EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=OLD.id
       AND public.result_assignment_has_evidence(to_jsonb(r)))
   OR EXISTS (SELECT 1 FROM public.audit_logs a WHERE a.organization_id=lab
       AND a.entity_type='results'
       AND (a.previous_value->>'sample_id'=OLD.id::text OR a.new_value->>'sample_id'=OLD.id::text)
       AND (public.result_assignment_has_evidence(a.previous_value) OR public.result_assignment_has_evidence(a.new_value))) THEN
   RAISE EXCEPTION 'Sample has analytical or QC history; controlled correction is required' USING ERRCODE='42501';
 END IF;
 IF nullif(btrim(NEW.field_id),'') IS NULL THEN
   RAISE EXCEPTION 'Field ID is required' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_sample_registration_labels() FROM PUBLIC,anon,authenticated,service_role;
-- The existing child-write trigger locks the parent before this guard runs.
CREATE TRIGGER zz_guard_sample_registration_labels BEFORE UPDATE OF field_id,location,depth ON public.samples
 FOR EACH ROW EXECUTE FUNCTION public.guard_sample_registration_labels();

CREATE FUNCTION public.correct_sample_registration_labels(_expected_actor uuid,_expected_lab uuid,
 _project_id uuid,_sample_id uuid,_expected_updated_at timestamptz,_field_id text,_location text,_depth text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); changed uuid;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Laboratory registration access required' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL OR nullif(btrim(_field_id),'') IS NULL THEN
   RAISE EXCEPTION 'Current sample revision and field ID required' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.samples s JOIN public.projects p
     ON p.id=s.project_id AND p.organization_id=s.organization_id
     WHERE s.id=_sample_id AND s.project_id=_project_id AND s.organization_id=lab
       AND s.status='received' AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL) THEN
   RAISE EXCEPTION 'Unstarted active laboratory sample required' USING ERRCODE='42501';
 END IF;
 UPDATE public.samples SET field_id=btrim(_field_id),location=nullif(btrim(_location),''),depth=nullif(btrim(_depth),'')
 WHERE id=_sample_id AND organization_id=lab AND project_id=_project_id AND updated_at=_expected_updated_at
 AND status='received' AND ROW(field_id,location,depth) IS DISTINCT FROM
     ROW(btrim(_field_id),nullif(btrim(_location),''),nullif(btrim(_depth),''))
 RETURNING id INTO changed;
 IF changed IS NULL THEN RAISE EXCEPTION 'Sample unchanged or revision stale; refresh' USING ERRCODE='PT409'; END IF;
 RETURN changed;
END;
$$;
REVOKE ALL ON FUNCTION public.correct_sample_registration_labels(uuid,uuid,uuid,uuid,timestamptz,text,text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.correct_sample_registration_labels(uuid,uuid,uuid,uuid,timestamptz,text,text,text) TO authenticated;
