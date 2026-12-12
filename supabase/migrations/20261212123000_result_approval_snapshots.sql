-- LL-07 / #40 CFG-14 and REP-11: preserve metadata at actual QA approval.
-- Existing approvals are deliberately not backfilled from today's configuration.
-- This is an approval record, not an issued certificate or electronic signature.
CREATE TABLE public.result_approval_snapshots (
  result_id uuid NOT NULL REFERENCES public.results(id) ON DELETE RESTRICT,
  organization_id uuid NOT NULL,
  sample_id uuid NOT NULL,
  approved_at timestamptz NOT NULL,
  approved_by uuid NOT NULL,
  approver_name text,
  metadata jsonb NOT NULL CHECK (jsonb_typeof(metadata) = 'object'),
  analytical_value jsonb NOT NULL CHECK (jsonb_typeof(analytical_value) = 'object'),
  PRIMARY KEY (result_id, approved_at)
);
CREATE INDEX result_approval_snapshots_lab_sample_idx
  ON public.result_approval_snapshots(organization_id, sample_id);
ALTER TABLE public.result_approval_snapshots ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.result_approval_snapshots FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.result_approval_snapshots TO authenticated;

-- Reporting roles may read only snapshots of results they can already see.
-- No client, including lab admins, can create, replace or delete a snapshot.
CREATE POLICY "Reporting roles read visible laboratory approval snapshots"
 ON public.result_approval_snapshots FOR SELECT TO authenticated
 USING (
   organization_id = (SELECT public.get_my_org_id())
   AND ((SELECT public.is_admin(auth.uid()))
     OR (SELECT public.has_role(auth.uid(), 'lab_supervisor'::public.lab_role))
     OR (SELECT public.has_role(auth.uid(), 'qa_officer'::public.lab_role)))
   AND EXISTS (
     SELECT 1 FROM public.results r
     WHERE r.id = result_approval_snapshots.result_id
       AND r.organization_id = result_approval_snapshots.organization_id
   )
 );

CREATE FUNCTION public.capture_result_approval_snapshot()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  config_snapshot jsonb;
  actor_name text;
BEGIN
  -- Offline fixture/migration maintenance without a real user is not approval
  -- evidence. Do not manufacture historical snapshots or authorship.
  IF actor IS NULL THEN RETURN NEW; END IF;
  IF lab IS NULL OR NEW.organization_id IS DISTINCT FROM lab
     OR NEW.approved_by IS DISTINCT FROM actor OR NEW.approved_at IS NULL
     OR NOT public.has_role(actor, 'qa_officer'::public.lab_role) THEN
    RAISE EXCEPTION 'Approval snapshot requires the actual laboratory QA approver'
      USING ERRCODE = '42501';
  END IF;
  -- Capture all reporting metadata in one statement, on the same transaction
  -- as approval. IDs and labels are retained even if catalog labels later change.
  SELECT jsonb_build_object(
    'parameter_config_id', c.id, 'parameter_id', p.id, 'method_id', m.id,
    'config_updated_at', c.updated_at, 'matrix', c.matrix,
    'canonical_unit', c.canonical_unit, 'mdl', c.mdl, 'loq', c.loq,
    'decimal_places', c.decimal_places, 'report_below_mdl_as', c.report_below_mdl_as,
    'parameter_name', p.name, 'parameter_abbr', p.abbreviation,
    'lab_section', p.lab_section, 'analyte_group', p.analyte_group,
    'method_code', m.code, 'method_name', m.name
  ) INTO config_snapshot
  FROM public.parameter_configs c
  JOIN public.parameters p ON p.id = c.parameter_id AND p.organization_id = lab
  JOIN public.methods m ON m.id = c.method_id AND m.organization_id = lab
  WHERE c.id = NEW.parameter_config_id AND c.organization_id = lab;
  IF config_snapshot IS NULL THEN
    RAISE EXCEPTION 'Approval reporting metadata cannot be verified'
      USING ERRCODE = '23514';
  END IF;
  SELECT nullif(btrim(p.full_name), '') INTO actor_name
  FROM public.profiles p WHERE p.id = actor AND p.organization_id = lab;

  INSERT INTO public.result_approval_snapshots
    (result_id, organization_id, sample_id, approved_at, approved_by,
     approver_name, metadata, analytical_value)
  VALUES (NEW.id, lab, NEW.sample_id, NEW.approved_at, actor, actor_name,
    config_snapshot, jsonb_build_object(
      'entered_value', NEW.entered_value, 'entered_unit', NEW.entered_unit,
      'canonical_value', NEW.canonical_value, 'canonical_unit', NEW.canonical_unit,
      'is_below_mdl', NEW.is_below_mdl, 'qualifier', NEW.qualifier,
      'is_calculated', NEW.is_calculated, 'entered_by', NEW.entered_by,
      'entered_at', NEW.entered_at, 'reviewed_by', NEW.reviewed_by,
      'reviewed_at', NEW.reviewed_at, 'revision_number', NEW.revision_number
    ));
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.capture_result_approval_snapshot() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER capture_result_approval_snapshot
 AFTER UPDATE OF status ON public.results
 FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status AND NEW.status = 'approved')
 EXECUTE FUNCTION public.capture_result_approval_snapshot();
