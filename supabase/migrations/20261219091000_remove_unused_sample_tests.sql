-- #24 SMP-06: permit removal of unused test assignments, not analytical evidence.
-- Parent project locks and ordinary result workflow triggers still apply. No
-- cancellation, partial release, or deletion of measured history is introduced.
CREATE FUNCTION public.result_assignment_has_evidence(doc jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path=''
AS $$
 SELECT coalesce(doc->>'status','draft')<>'draft'
 OR coalesce(doc->>'revision_number','0')<>'0'
 OR coalesce(doc->>'is_calculated','false')='true'
 OR coalesce(doc->>'is_below_mdl','false')='true'
 OR EXISTS (SELECT 1 FROM unnest(ARRAY[
   'entered_value','canonical_value','entered_unit','canonical_unit','entered_at',
   'analysis_date','batch_id','instrument_id','qualifier','analyst_notes',
   'reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes',
   'rejected_by','rejected_at','rejection_reason','previous_value','revision_reason',
   'calculation_provenance_id'
 ]) AS fields(key) WHERE nullif(btrim(doc->>fields.key),'') IS NOT NULL)
$$;
REVOKE ALL ON FUNCTION public.result_assignment_has_evidence(jsonb) FROM PUBLIC,anon,authenticated,service_role;

-- Runs after the existing project-lock trigger (alphabetical trigger order).
-- Applies to direct API deletes as well as the explicit UI RPC.
CREATE FUNCTION public.guard_unused_test_removal()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL THEN RETURN OLD; END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Assignment removal requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF lab IS NULL OR OLD.organization_id IS DISTINCT FROM lab
   OR NOT coalesce(public.is_admin(actor),false)
   OR NOT EXISTS (SELECT 1 FROM public.samples s JOIN public.projects p
      ON p.id=s.project_id AND p.organization_id=s.organization_id
      WHERE s.id=OLD.sample_id AND s.organization_id=lab AND p.status='active'
        AND p.results_issued_date IS NULL AND p.released_at IS NULL) THEN
   RAISE EXCEPTION 'Active laboratory administrator required' USING ERRCODE='42501';
 END IF;
 IF public.result_assignment_has_evidence(to_jsonb(OLD))
   OR EXISTS (SELECT 1 FROM public.audit_logs a WHERE a.organization_id=lab
     AND a.entity_type='results' AND a.entity_id=OLD.id
     AND (public.result_assignment_has_evidence(a.previous_value)
       OR public.result_assignment_has_evidence(a.new_value)))
   OR EXISTS (SELECT 1 FROM public.result_approval_snapshots a WHERE a.result_id=OLD.id)
   OR EXISTS (SELECT 1 FROM public.result_calculation_provenance c WHERE c.result_id=OLD.id)
   OR EXISTS (SELECT 1 FROM public.validation_errors v WHERE v.result_id=OLD.id) THEN
   RAISE EXCEPTION 'Test assignment has analytical or review evidence and cannot be removed' USING ERRCODE='42501';
 END IF;
 RETURN OLD;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_unused_test_removal() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zz_guard_unused_test_removal BEFORE DELETE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.guard_unused_test_removal();

-- Check the full DELETE statement, so bulk requests cannot remove all tests
-- even when every individual row was empty. A failure rolls back audit and
-- derived sample status as well as the removed assignments.
CREATE FUNCTION public.guard_remaining_sample_tests()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
BEGIN
 IF auth.uid() IS NOT NULL AND EXISTS (
   SELECT 1 FROM removed_test_assignments r JOIN public.samples s
     ON s.id=r.sample_id AND s.organization_id=r.organization_id
   WHERE NOT EXISTS (SELECT 1 FROM public.results remaining WHERE remaining.sample_id=s.id)
 ) THEN
   RAISE EXCEPTION 'A registered sample must retain at least one assigned test' USING ERRCODE='23514';
 END IF;
 RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_remaining_sample_tests() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zz_guard_remaining_sample_tests AFTER DELETE ON public.results
 REFERENCING OLD TABLE AS removed_test_assignments FOR EACH STATEMENT
 EXECUTE FUNCTION public.guard_remaining_sample_tests();

-- Bind removal to the exact laboratory, actor, project and reviewed row revision.
-- Invoker privileges and RLS remain in force; the triggers independently enforce
-- evidence and completeness, including requests sent directly to the table.
CREATE FUNCTION public.remove_unused_sample_test(_expected_actor uuid,_expected_lab uuid,
 _project_id uuid,_result_id uuid,_expected_updated_at timestamptz)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); removed uuid;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab OR NOT coalesce(public.is_admin(actor),false) THEN
   RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL THEN
   RAISE EXCEPTION 'Test revision required' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.results r JOIN public.samples s
     ON s.id=r.sample_id AND s.organization_id=r.organization_id
     JOIN public.projects p ON p.id=s.project_id AND p.organization_id=s.organization_id
     WHERE r.id=_result_id AND r.organization_id=lab AND p.id=_project_id
       AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL) THEN
   RAISE EXCEPTION 'Active laboratory test assignment required' USING ERRCODE='42501';
 END IF;
 DELETE FROM public.results WHERE id=_result_id AND organization_id=lab
   AND updated_at=_expected_updated_at RETURNING id INTO removed;
 IF removed IS NULL THEN
   RAISE EXCEPTION 'Test assignment changed; refresh and retry' USING ERRCODE='PT409';
 END IF;
 RETURN removed;
END;
$$;
REVOKE ALL ON FUNCTION public.remove_unused_sample_test(uuid,uuid,uuid,uuid,timestamptz)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.remove_unused_sample_test(uuid,uuid,uuid,uuid,timestamptz) TO authenticated;
