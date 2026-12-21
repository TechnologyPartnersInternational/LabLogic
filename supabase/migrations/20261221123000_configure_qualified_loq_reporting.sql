-- #25: explicit, documented method-specific qualified estimate policy. No
-- existing approvals or measured points are rewritten. Legacy default is <LOQ.
ALTER TABLE public.parameter_configs ADD COLUMN report_below_loq_as text NOT NULL DEFAULT '<LOQ',
 ADD COLUMN loq_reporting_reference text,
 ADD CONSTRAINT parameter_configs_below_loq_policy_check CHECK (
   (report_below_loq_as='<LOQ' AND loq_reporting_reference IS NULL)
   OR (report_below_loq_as='qualified_value' AND loq_reporting_reference IS NOT NULL
       AND char_length(btrim(loq_reporting_reference)) BETWEEN 1 AND 500
       AND mdl IS NOT NULL AND loq IS NOT NULL AND mdl>=0 AND loq>mdl)
 );
CREATE FUNCTION public.guard_assigned_loq_reporting_policy()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $guard$
BEGIN
 IF NEW.report_below_loq_as IS DISTINCT FROM OLD.report_below_loq_as
 OR NEW.loq_reporting_reference IS DISTINCT FROM OLD.loq_reporting_reference THEN
   PERFORM 1 FROM public.parameter_configs WHERE id=OLD.id FOR UPDATE;
   IF EXISTS(SELECT 1 FROM public.results WHERE parameter_config_id=OLD.id) THEN
     RAISE EXCEPTION 'Assigned parameter configuration requires a controlled revision' USING ERRCODE='23514';
   END IF;
 END IF;
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_assigned_loq_reporting_policy() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_assigned_loq_reporting_policy BEFORE UPDATE OF report_below_loq_as,loq_reporting_reference ON public.parameter_configs
 FOR EACH ROW EXECUTE FUNCTION public.guard_assigned_loq_reporting_policy();

CREATE OR REPLACE FUNCTION public.capture_result_approval_snapshot()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $capture$
DECLARE
 actor uuid := auth.uid();
 lab uuid;
 actor_name text;
 qa_allowed boolean;
 expected_count bigint;
 invalid_actor boolean;
 inserted_count bigint;
BEGIN
 -- Offline fixtures and maintenance still cannot manufacture approval evidence.
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF NOT EXISTS (SELECT 1 FROM approval_new WHERE status='approved') THEN RETURN NULL; END IF;
 lab:=public.get_my_org_id();
 qa_allowed:=lab IS NOT NULL AND coalesce(public.has_role(actor,'qa_officer'::public.lab_role),false);
 SELECT nullif(btrim(p.full_name),'') INTO actor_name
 FROM public.profiles p WHERE p.id=actor AND p.organization_id=lab;
 -- REV-15: one transition-table match, rather than three repeated joins.
 -- FULL JOIN forces a hash/merge-capable plan and preserves missing-old
 -- rejection; filter away old-only rows. A single materialized changed set
 -- drives authorization, expected cardinality, catalogue and insertion.
 WITH approved AS MATERIALIZED (
   SELECT n.*,o.id AS previous_id FROM approval_new n FULL JOIN approval_old o ON o.id=n.id
   WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status
 ), counts AS MATERIALIZED (
   SELECT count(*) AS expected_count,
     coalesce(bool_or(previous_id IS NULL OR organization_id IS DISTINCT FROM lab
       OR approved_by IS DISTINCT FROM actor OR approved_at IS NULL),false) AS bad_actor
   FROM approved
 ), catalogue AS MATERIALIZED (
   SELECT c.id AS config_id,
    jsonb_build_object(
    'parameter_config_id', c.id, 'parameter_id', p.id, 'method_id', m.id,
    'config_updated_at', c.updated_at, 'matrix', c.matrix,
    'canonical_unit', c.canonical_unit, 'mdl', c.mdl, 'loq', c.loq,
    'decimal_places', c.decimal_places, 'report_below_mdl_as', c.report_below_mdl_as,
    'parameter_name', p.name, 'parameter_abbr', p.abbreviation,
    'lab_section', p.lab_section, 'analyte_group', p.analyte_group,
    'method_code', m.code, 'method_name', m.name
  ) || CASE WHEN c.significant_figures IS NULL THEN '{}'::jsonb
      ELSE jsonb_build_object('significant_figures',c.significant_figures) END
    || CASE WHEN coalesce(cardinality(c.allowed_units),0)=0 THEN '{}'::jsonb ELSE jsonb_build_object('allowed_units',c.allowed_units) END
    || CASE WHEN c.report_below_loq_as='<LOQ' THEN '{}'::jsonb ELSE jsonb_build_object('report_below_loq_as',c.report_below_loq_as,'loq_reporting_reference',btrim(c.loq_reporting_reference)) END
    || CASE WHEN c.qc_limit_reference IS NULL THEN '{}'::jsonb
      ELSE jsonb_build_object('qc_limits',jsonb_strip_nulls(jsonb_build_object(
        'FB',c.qc_field_blank_max,'TB',c.qc_trip_blank_max,'EB',c.qc_equipment_blank_max,
        'DUP',c.qc_duplicate_max_rpd,'MS_min',c.qc_spike_min_recovery,'MS_max',c.qc_spike_max_recovery,'reference',btrim(c.qc_limit_reference),'block_on_failure',c.qc_block_on_failure))) END AS metadata
   FROM (SELECT DISTINCT parameter_config_id FROM approved) k
   JOIN public.parameter_configs c ON c.id=k.parameter_config_id AND c.organization_id=lab
   JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
   JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
 ), inserted AS (
 INSERT INTO public.result_approval_snapshots
  (result_id,organization_id,sample_id,approved_at,approved_by,approver_name,metadata,analytical_value)
 SELECT n.id,lab,n.sample_id,n.approved_at,actor,actor_name,catalogue.metadata,
  jsonb_build_object(
      'entered_value', n.entered_value, 'entered_unit', n.entered_unit,
      'canonical_value', n.canonical_value, 'canonical_unit', n.canonical_unit,
      'is_below_mdl', n.is_below_mdl, 'qualifier', n.qualifier,
      'is_calculated', n.is_calculated, 'calculation_provenance_id', n.calculation_provenance_id, 'entered_by', n.entered_by,
      'entered_at', n.entered_at, 'analysis_date', n.analysis_date, 'batch_id', n.batch_id, 'instrument_id', n.instrument_id, 'draft_edit_reason', n.draft_edit_reason, 'draft_edit_number', n.draft_edit_number, 'draft_handover_history', n.draft_handover_history, 'submission_warning_explanation', n.submission_warning_explanation, 'reviewed_by', n.reviewed_by,
      'reviewed_at', n.reviewed_at, 'revision_number', n.revision_number
    )
 FROM approved n JOIN catalogue ON catalogue.config_id=n.parameter_config_id
 CROSS JOIN counts
 WHERE qa_allowed AND NOT counts.bad_actor
 RETURNING 1
 )
 SELECT counts.expected_count,counts.bad_actor,(SELECT count(*) FROM inserted)
 INTO expected_count,invalid_actor,inserted_count FROM counts;
 IF expected_count=0 THEN RETURN NULL; END IF;
 IF NOT qa_allowed OR invalid_actor THEN
   RAISE EXCEPTION 'Approval snapshot requires the actual laboratory QA approver'
     USING ERRCODE='42501';
 END IF;
 -- A missing catalogue join must abort the entire approval, not silently
 -- produce partial snapshots. A duplicate key also aborts the statement.
 IF inserted_count<>expected_count THEN
   RAISE EXCEPTION 'Approval reporting metadata cannot be verified' USING ERRCODE='23514';
 END IF;
 RETURN NULL;
END;
$capture$;
