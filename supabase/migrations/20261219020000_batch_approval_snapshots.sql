-- #35/#40: latest isolated scale rehearsal (50425803821) timed out during
-- QA approval. The rollback-only profile measured 4,000 snapshot trigger
-- calls (706ms on the profiled connection), including repeated actor and
-- catalogue queries. Insert the same immutable evidence in one statement.
-- The invoker transition guard, RLS, project locks, matrix checks, actual
-- timestamps and actor checks remain unchanged. Do not raise the timeout.
CREATE OR REPLACE FUNCTION public.capture_result_approval_snapshot()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $capture$
DECLARE
 actor uuid := auth.uid();
 lab uuid;
 actor_name text;
 expected_count bigint;
 inserted_count bigint;
BEGIN
 -- Offline fixtures and maintenance still cannot manufacture approval evidence.
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT count(*) INTO expected_count
 FROM approval_new n LEFT JOIN approval_old o ON o.id=n.id
 WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status;
 IF expected_count=0 THEN RETURN NULL; END IF;
 lab:=public.get_my_org_id();
 IF lab IS NULL OR NOT public.has_role(actor,'qa_officer'::public.lab_role)
 OR EXISTS (
   SELECT 1 FROM approval_new n LEFT JOIN approval_old o ON o.id=n.id
   WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status
     AND (o.id IS NULL OR n.organization_id IS DISTINCT FROM lab
          OR n.approved_by IS DISTINCT FROM actor OR n.approved_at IS NULL)
 ) THEN
   RAISE EXCEPTION 'Approval snapshot requires the actual laboratory QA approver'
     USING ERRCODE='42501';
 END IF;
 SELECT nullif(btrim(p.full_name),'') INTO actor_name
 FROM public.profiles p WHERE p.id=actor AND p.organization_id=lab;
 INSERT INTO public.result_approval_snapshots
  (result_id,organization_id,sample_id,approved_at,approved_by,approver_name,metadata,analytical_value)
 SELECT n.id,lab,n.sample_id,n.approved_at,actor,actor_name,
  jsonb_build_object(
    'parameter_config_id', c.id, 'parameter_id', p.id, 'method_id', m.id,
    'config_updated_at', c.updated_at, 'matrix', c.matrix,
    'canonical_unit', c.canonical_unit, 'mdl', c.mdl, 'loq', c.loq,
    'decimal_places', c.decimal_places, 'report_below_mdl_as', c.report_below_mdl_as,
    'parameter_name', p.name, 'parameter_abbr', p.abbreviation,
    'lab_section', p.lab_section, 'analyte_group', p.analyte_group,
    'method_code', m.code, 'method_name', m.name
  ),
  jsonb_build_object(
      'entered_value', n.entered_value, 'entered_unit', n.entered_unit,
      'canonical_value', n.canonical_value, 'canonical_unit', n.canonical_unit,
      'is_below_mdl', n.is_below_mdl, 'qualifier', n.qualifier,
      'is_calculated', n.is_calculated, 'calculation_provenance_id', n.calculation_provenance_id, 'entered_by', n.entered_by,
      'entered_at', n.entered_at, 'reviewed_by', n.reviewed_by,
      'reviewed_at', n.reviewed_at, 'revision_number', n.revision_number
    )
 FROM approval_new n JOIN approval_old o ON o.id=n.id
 JOIN public.parameter_configs c ON c.id=n.parameter_config_id AND c.organization_id=lab
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
 JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
 WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status;
 GET DIAGNOSTICS inserted_count=ROW_COUNT;
 -- A missing catalogue join must abort the entire approval, not silently
 -- produce partial snapshots. A duplicate key also aborts the statement.
 IF inserted_count<>expected_count THEN
   RAISE EXCEPTION 'Approval reporting metadata cannot be verified' USING ERRCODE='23514';
 END IF;
 RETURN NULL;
END;
$capture$;
REVOKE ALL ON FUNCTION public.capture_result_approval_snapshot() FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER capture_result_approval_snapshot ON public.results;
CREATE TRIGGER capture_result_approval_snapshot
 AFTER UPDATE ON public.results
 REFERENCING OLD TABLE AS approval_old NEW TABLE AS approval_new
 FOR EACH STATEMENT EXECUTE FUNCTION public.capture_result_approval_snapshot();
