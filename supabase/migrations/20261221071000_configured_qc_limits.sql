-- #23: approval-time configured maxima for individually classified field/trip/equipment
-- blanks and duplicate RPD. No default limit, no inferred acceptance for censored records.
-- Capture optional spike recovery limits as well; separate controlled evidence is recorded
-- by the subsequent migration. None of these comparisons alone authorizes release.
ALTER TABLE public.parameter_configs
 ADD COLUMN qc_field_blank_max numeric CHECK (qc_field_blank_max IS NULL OR (qc_field_blank_max >= 0 AND qc_field_blank_max <= 999999.999999)),
 ADD COLUMN qc_trip_blank_max numeric CHECK (qc_trip_blank_max IS NULL OR (qc_trip_blank_max >= 0 AND qc_trip_blank_max <= 999999.999999)),
 ADD COLUMN qc_equipment_blank_max numeric CHECK (qc_equipment_blank_max IS NULL OR (qc_equipment_blank_max >= 0 AND qc_equipment_blank_max <= 999999.999999)),
 ADD COLUMN qc_duplicate_max_rpd numeric CHECK (qc_duplicate_max_rpd IS NULL OR (qc_duplicate_max_rpd >= 0 AND qc_duplicate_max_rpd <= 200)),
 ADD COLUMN qc_spike_min_recovery numeric CHECK (qc_spike_min_recovery IS NULL OR qc_spike_min_recovery BETWEEN 0 AND 1000000),
 ADD COLUMN qc_spike_max_recovery numeric CHECK (qc_spike_max_recovery IS NULL OR qc_spike_max_recovery BETWEEN 0 AND 1000000),
 ADD CONSTRAINT qc_spike_range_required CHECK ((qc_spike_min_recovery IS NULL AND qc_spike_max_recovery IS NULL) OR (qc_spike_min_recovery IS NOT NULL AND qc_spike_max_recovery IS NOT NULL AND qc_spike_min_recovery<=qc_spike_max_recovery)),
 ADD COLUMN qc_limit_reference text,
 ADD COLUMN qc_block_on_failure boolean NOT NULL DEFAULT false,
 ADD CONSTRAINT qc_block_requires_approved_limits CHECK (NOT qc_block_on_failure OR qc_limit_reference IS NOT NULL),
 -- Blocking spike recovery must be recordable in an explicit, additive mass concentration.
 ADD CONSTRAINT qc_spike_blocking_unit_supported CHECK (
   NOT qc_block_on_failure OR qc_spike_min_recovery IS NULL OR
   (canonical_unit IS NOT NULL AND canonical_unit ~ '^(ng|ug|µg|μg|mg|g|kg)/(L|mL|kg|g|m3|m³)( .+)?$')),
 ADD CONSTRAINT qc_limit_reference_required CHECK (
   (qc_limit_reference IS NULL AND qc_field_blank_max IS NULL AND qc_trip_blank_max IS NULL AND qc_equipment_blank_max IS NULL AND qc_duplicate_max_rpd IS NULL AND qc_spike_min_recovery IS NULL)
   OR (qc_limit_reference IS NOT NULL AND length(btrim(qc_limit_reference)) BETWEEN 1 AND 500
       AND (qc_field_blank_max IS NOT NULL OR qc_trip_blank_max IS NOT NULL OR qc_equipment_blank_max IS NOT NULL OR qc_duplicate_max_rpd IS NOT NULL OR qc_spike_min_recovery IS NOT NULL)));

CREATE FUNCTION public.guard_assigned_qc_limits()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $guard$
BEGIN
 IF ROW(NEW.qc_field_blank_max,NEW.qc_trip_blank_max,NEW.qc_equipment_blank_max,NEW.qc_duplicate_max_rpd,NEW.qc_spike_min_recovery,NEW.qc_spike_max_recovery,NEW.qc_limit_reference,NEW.qc_block_on_failure)
    IS DISTINCT FROM ROW(OLD.qc_field_blank_max,OLD.qc_trip_blank_max,OLD.qc_equipment_blank_max,OLD.qc_duplicate_max_rpd,OLD.qc_spike_min_recovery,OLD.qc_spike_max_recovery,OLD.qc_limit_reference,OLD.qc_block_on_failure) THEN
   PERFORM 1 FROM public.parameter_configs WHERE id=OLD.id FOR UPDATE;
   IF EXISTS (SELECT 1 FROM public.results WHERE parameter_config_id=OLD.id) THEN
     RAISE EXCEPTION 'Assigned parameter configuration requires a controlled revision' USING ERRCODE='23514';
   END IF;
 END IF;
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_assigned_qc_limits() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_assigned_qc_limits BEFORE UPDATE OF qc_field_blank_max,qc_trip_blank_max,qc_equipment_blank_max,qc_duplicate_max_rpd,qc_spike_min_recovery,qc_spike_max_recovery,qc_limit_reference,qc_block_on_failure ON public.parameter_configs
 FOR EACH ROW EXECUTE FUNCTION public.guard_assigned_qc_limits();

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

CREATE OR REPLACE FUNCTION public.get_blank_qc_evidence(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_type text
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,
 quantified_value numeric,mdl numeric,loq numeric,batch_id text,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $blank$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); blank public.samples%ROWTYPE;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 SELECT s.* INTO blank FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab
    AND s.sample_type IN ('FB','TB','EB') AND s.sample_type=_expected_type AND s.status<>'cancelled';
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory blank unavailable or classification changed' USING ERRCODE='42501'; END IF;
 RETURN QUERY
 WITH readings AS (
   SELECT r.parameter_config_id AS cfg,r.batch_id AS batch,r.status,r.approved_at,
     a.metadata AS meta,a.analytical_value AS val,
     count(*) OVER (PARTITION BY r.parameter_config_id) AS n
   FROM public.results r LEFT JOIN public.result_approval_snapshots a
     ON a.result_id=r.id AND a.organization_id=lab AND a.sample_id=r.sample_id
     AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.organization_id=lab AND r.sample_id=blank.id
 ), unique_readings AS (
   SELECT r.*, CASE WHEN r.status='approved' AND r.approved_at IS NOT NULL
       AND r.val->'is_calculated'='false'::jsonb
       AND r.meta->>'matrix'=blank.matrix::text
       AND r.meta->>'parameter_config_id'=r.cfg::text
       AND nullif(btrim(r.val->>'canonical_unit'),'') IS NOT NULL
       AND r.val->>'canonical_unit'=r.meta->>'canonical_unit'
       AND jsonb_typeof(r.meta->'mdl')='number' AND jsonb_typeof(r.meta->'loq')='number'
     THEN CASE WHEN (r.meta->>'mdl')::numeric>=0 AND (r.meta->>'loq')::numeric>=(r.meta->>'mdl')::numeric THEN true ELSE false END
     ELSE false END AS valid_context
   FROM readings r WHERE r.n=1
 ), evidence AS (
   SELECT r.*, CASE WHEN r.valid_context AND r.val->'is_below_mdl'='false'::jsonb
       AND r.val->'qualifier'='null'::jsonb AND jsonb_typeof(r.val->'canonical_value')='number'
     THEN CASE WHEN (r.val->>'canonical_value')::numeric>=greatest((r.meta->>'mdl')::numeric,(r.meta->>'loq')::numeric,0)
       THEN (r.val->>'canonical_value')::numeric END END AS measured
   FROM unique_readings r
 ), cfgs AS (SELECT DISTINCT r.cfg FROM readings r)
 SELECT k.cfg,coalesce(e.meta->>'parameter_name',k.cfg::text),
   CASE WHEN e.valid_context THEN e.val->>'canonical_unit' END,e.measured,
   CASE WHEN e.valid_context THEN (e.meta->>'mdl')::numeric END,
   CASE WHEN e.valid_context THEN (e.meta->>'loq')::numeric END,
   CASE WHEN e.valid_context THEN nullif(btrim(e.batch::text),'') END,
   CASE WHEN e.cfg IS NULL THEN 'Ambiguous analytical records; not assessed'
        WHEN e.valid_context IS DISTINCT FROM true THEN 'Missing or unapproved measured evidence; not assessed'
        WHEN e.measured IS NULL THEN 'Censored or unquantified evidence; not assessed'
        WHEN nullif(btrim(e.batch::text),'') IS NULL THEN 'Analytical batch not recorded; not assessed'
        WHEN jsonb_typeof(e.meta->'qc_limits'->blank.sample_type)='number'
          AND nullif(btrim(e.meta->'qc_limits'->>'reference'),'') IS NOT NULL
          AND (e.meta->'qc_limits'->>blank.sample_type)::numeric BETWEEN 0 AND 999999.999999
        THEN (CASE WHEN e.measured <= (e.meta->'qc_limits'->>blank.sample_type)::numeric
              THEN 'Pass' ELSE 'Fail' END)
          || ': maximum ' || (e.meta->'qc_limits'->>blank.sample_type)
          || ' ' || (e.val->>'canonical_unit') || ' (' || (e.meta->'qc_limits'->>'reference') || ')'
        ELSE 'Not assessed: approved blank limit not configured' END
 FROM cfgs k LEFT JOIN evidence e ON e.cfg=k.cfg
 ORDER BY 2,k.cfg;
END;
$blank$;

CREATE OR REPLACE FUNCTION public.get_duplicate_qc_comparison(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,
 native_value numeric,duplicate_value numeric,rpd_percent numeric,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $compare$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); child public.samples%ROWTYPE; native public.samples%ROWTYPE;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab AND s.sample_type='DUP' AND s.status<>'cancelled';
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory duplicate unavailable' USING ERRCODE='42501'; END IF;
 SELECT s.* INTO native FROM public.samples s WHERE s.id=child.qc_parent_sample_id AND s.organization_id=lab
    AND s.project_id=child.project_id AND s.matrix=child.matrix AND s.sample_type IN ('grab','composite') AND s.status<>'cancelled';
 IF NOT FOUND THEN RAISE EXCEPTION 'An explicit comparable native sample is required' USING ERRCODE='23514'; END IF;
 RETURN QUERY
 WITH readings AS (
   SELECT r.sample_id,r.parameter_config_id,r.batch_id,r.status,r.approved_at,
       a.metadata AS meta,a.analytical_value AS val,
       count(*) OVER (PARTITION BY r.sample_id,r.parameter_config_id) AS n
   FROM public.results r
   LEFT JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.organization_id=lab
     AND a.sample_id=r.sample_id AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.organization_id=lab AND r.sample_id IN (child.id,native.id)
 ), unique_readings AS (
   SELECT r.*,
     CASE WHEN r.status='approved' AND r.approved_at IS NOT NULL
         AND r.val->'is_calculated'='false'::jsonb AND r.val->'is_below_mdl'='false'::jsonb
         AND r.val->'qualifier'='null'::jsonb
         AND jsonb_typeof(r.val->'canonical_value')='number'
         AND jsonb_typeof(r.meta->'mdl')='number' AND jsonb_typeof(r.meta->'loq')='number'
         AND nullif(btrim(r.val->>'canonical_unit'),'') IS NOT NULL
         AND r.val->>'canonical_unit'=r.meta->>'canonical_unit'
         AND r.meta->>'matrix'=child.matrix::text
         AND r.meta->>'parameter_config_id'=r.parameter_config_id::text
       THEN CASE WHEN (r.meta->>'mdl')::numeric>=0 AND (r.meta->>'loq')::numeric>=(r.meta->>'mdl')::numeric
           AND (r.val->>'canonical_value')::numeric>=greatest((r.meta->>'mdl')::numeric,(r.meta->>'loq')::numeric,0)
         THEN (r.val->>'canonical_value')::numeric END END AS measured
   FROM readings r WHERE r.n=1
 ), cfgs AS (SELECT DISTINCT r.parameter_config_id AS cfg FROM readings r),
 pairs AS (
   SELECT k.cfg,coalesce(d.meta->>'parameter_name',n.meta->>'parameter_name',k.cfg::text) AS label,
     CASE WHEN d.val->>'canonical_unit'=n.val->>'canonical_unit' THEN d.val->>'canonical_unit' END AS basis,
     n.measured AS nv,d.measured AS dv,n.meta AS meta,
     CASE WHEN n.measured IS NULL OR d.measured IS NULL THEN 'Missing, ambiguous, censored or unapproved analytical evidence'
       WHEN nullif(btrim(n.batch_id::text),'') IS NULL OR nullif(btrim(d.batch_id::text),'') IS NULL OR n.batch_id<>d.batch_id THEN 'Matching analytical batch not recorded'
       WHEN n.meta IS DISTINCT FROM d.meta OR n.val->>'canonical_unit' IS DISTINCT FROM d.val->>'canonical_unit' THEN 'Approval-time analytical configuration differs'
       WHEN n.measured+d.measured=0 THEN 'RPD undefined when both results are zero'
       ELSE 'Not assessed: approved acceptance limit not configured' END AS note
   FROM cfgs k LEFT JOIN unique_readings n ON n.sample_id=native.id AND n.parameter_config_id=k.cfg
   LEFT JOIN unique_readings d ON d.sample_id=child.id AND d.parameter_config_id=k.cfg
 )
 SELECT p.cfg,p.label,p.basis,CASE WHEN p.basis IS NOT NULL THEN p.nv END,CASE WHEN p.basis IS NOT NULL THEN p.dv END,
   CASE WHEN p.note='Not assessed: approved acceptance limit not configured'
     THEN round(200*abs(p.nv-p.dv)/(p.nv+p.dv),4) END,
   CASE WHEN p.note='Not assessed: approved acceptance limit not configured'
     AND jsonb_typeof(p.meta->'qc_limits'->'DUP')='number'
     AND nullif(btrim(p.meta->'qc_limits'->>'reference'),'') IS NOT NULL
     AND (p.meta->'qc_limits'->>'DUP')::numeric BETWEEN 0 AND 200
     THEN (CASE WHEN 200*abs(p.nv-p.dv) <= (p.meta->'qc_limits'->>'DUP')::numeric*(p.nv+p.dv)
       THEN 'Pass' ELSE 'Fail' END) || ': maximum RPD ' || (p.meta->'qc_limits'->>'DUP')
         || '% (' || (p.meta->'qc_limits'->>'reference') || ')'
     ELSE p.note END
 FROM pairs p ORDER BY p.label,p.cfg;
END;
$compare$;
