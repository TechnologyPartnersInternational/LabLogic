-- #8/#15/#16/#21/#24/#27/#29/#32/#33/#34/#35/#37/#40: represent deterministic application conflicts as HTTP 409.
-- Deliberately raising SQLSTATE 40001 (serialization_failure) in an RPC causes
-- PostgREST's transient transaction retry mechanism to retry until gateway timeout.
-- Supabase recommends a non-retryable SQLSTATE, including the PT409 HTTP mapping:
-- https://supabase.com/kb/troubleshooting/high-cpu-and-infinite-transaction-retries-when-using-custom-error-codes-in-rpc-functions-77326b
-- Each complete definition below is copied from the last migration creating the
-- same signature, changing only the intentionally raised ERRCODE to PT409
-- (and using CREATE OR REPLACE), so all ACLs and transaction/authorization
-- behavior are preserved. Real PostgreSQL serialization failures are unchanged.

-- Last definition: 20261212003000_atomic_draft_results.sql
CREATE OR REPLACE FUNCTION public.save_draft_results(_project_id uuid, _updates jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  item jsonb;
  patch jsonb;
  target uuid;
  expected timestamptz;
  affected integer;
  saved integer := 0;
BEGIN
  IF actor IS NULL OR lab IS NULL THEN
    RAISE EXCEPTION 'Laboratory login required' USING ERRCODE='42501';
  END IF;
  IF _updates IS NULL OR jsonb_typeof(_updates) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid draft batch' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(_updates) NOT BETWEEN 1 AND 5000 THEN
    RAISE EXCEPTION 'Draft batch must contain 1 to 5000 results' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(_updates) e
    WHERE jsonb_typeof(e) IS DISTINCT FROM 'object'
      OR jsonb_typeof(e->'id') IS DISTINCT FROM 'string'
      OR jsonb_typeof(e->'expectedUpdatedAt') IS DISTINCT FROM 'string'
      OR jsonb_typeof(e->'patch') IS DISTINCT FROM 'object') THEN
    RAISE EXCEPTION 'Invalid draft batch item' USING ERRCODE='22023';
  END IF;
  IF (SELECT count(DISTINCT (e->>'id')::uuid) FROM jsonb_array_elements(_updates) e)
      <> jsonb_array_length(_updates) THEN
    RAISE EXCEPTION 'Duplicate result in draft batch' USING ERRCODE='22023';
  END IF;
  -- Consistent ordering; no partial commits. Any failed row aborts the RPC.
  FOR item IN SELECT e FROM jsonb_array_elements(_updates) e ORDER BY (e->>'id')::uuid LOOP
    target := (item->>'id')::uuid;
    expected := (item->>'expectedUpdatedAt')::timestamptz;
    patch := item->'patch';
    IF patch='{}'::jsonb OR EXISTS (SELECT 1 FROM jsonb_object_keys(patch) k
      WHERE k NOT IN ('entered_value','entered_unit','canonical_value','canonical_unit',
                      'qualifier','is_below_mdl','analyst_notes')) THEN
      RAISE EXCEPTION 'Unsupported draft change' USING ERRCODE='22023';
    END IF;
    UPDATE public.results r SET
      entered_value=CASE WHEN patch?'entered_value' THEN patch->>'entered_value' ELSE r.entered_value END,
      entered_unit=CASE WHEN patch?'entered_unit' THEN patch->>'entered_unit' ELSE r.entered_unit END,
      canonical_value=CASE WHEN patch?'canonical_value' THEN (patch->>'canonical_value')::numeric ELSE r.canonical_value END,
      canonical_unit=CASE WHEN patch?'canonical_unit' THEN patch->>'canonical_unit' ELSE r.canonical_unit END,
      qualifier=CASE WHEN patch?'qualifier' THEN patch->>'qualifier' ELSE r.qualifier END,
      is_below_mdl=CASE WHEN patch?'is_below_mdl' THEN (patch->>'is_below_mdl')::boolean ELSE r.is_below_mdl END,
      analyst_notes=CASE WHEN patch?'analyst_notes' THEN patch->>'analyst_notes' ELSE r.analyst_notes END,
      entered_by=CASE WHEN patch?'entered_value' THEN actor ELSE r.entered_by END,
      updated_at=clock_timestamp()
    WHERE r.id=target AND r.organization_id=lab AND r.status='draft'
      AND r.is_calculated IS NOT TRUE AND r.updated_at=expected
      AND EXISTS (SELECT 1 FROM public.samples s WHERE s.id=r.sample_id
        AND s.project_id=_project_id AND s.organization_id=lab);
    GET DIAGNOSTICS affected = ROW_COUNT;
    IF affected<>1 THEN
      RAISE EXCEPTION 'Draft batch conflict: a result changed or is not editable. No batch changes were committed.'
        USING ERRCODE='PT409';
    END IF;
    saved:=saved+1;
  END LOOP;
  RETURN saved;
END;
$$;

-- Last definition: 20261212073000_atomic_review_batch.sql
CREATE OR REPLACE FUNCTION public.transition_review_results(_project_id uuid, _stage public.result_status, _action text, _items jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  item jsonb;
  next_status public.result_status;
  affected integer;
  changed integer := 0;
BEGIN
  IF actor IS NULL OR lab IS NULL OR _stage IS NULL OR _stage NOT IN ('pending_review','reviewed')
    OR NOT (CASE WHEN _stage='pending_review' THEN public.has_role(actor,'lab_supervisor')
                 ELSE public.has_role(actor,'qa_officer') END) THEN
    RAISE EXCEPTION 'Authorized review role required' USING ERRCODE='42501';
  END IF;
  IF _action IS NULL OR _action NOT IN ('approve','reject') OR jsonb_typeof(_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid review batch' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(_items) NOT BETWEEN 1 AND 5000 THEN
    RAISE EXCEPTION 'Select 1 to 5000 results' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(_items) e
    WHERE jsonb_typeof(e) IS DISTINCT FROM 'object'
       OR jsonb_typeof(e->'id') IS DISTINCT FROM 'string'
       OR jsonb_typeof(e->'expectedUpdatedAt') IS DISTINCT FROM 'string'
       OR (_action='reject' AND (jsonb_typeof(e->'reason') IS DISTINCT FROM 'string' OR nullif(btrim(e->>'reason'),'') IS NULL))) THEN
    RAISE EXCEPTION 'Invalid review item' USING ERRCODE='22023';
  END IF;
  IF (SELECT count(DISTINCT (e->>'id')::uuid) FROM jsonb_array_elements(_items) e) <> jsonb_array_length(_items) THEN
    RAISE EXCEPTION 'Duplicate result in review batch' USING ERRCODE='22023';
  END IF;
  next_status := CASE WHEN _action='reject' THEN 'draft'::public.result_status
                      WHEN _stage='pending_review' THEN 'reviewed'::public.result_status ELSE 'approved'::public.result_status END;
  FOR item IN SELECT e FROM jsonb_array_elements(_items) e ORDER BY (e->>'id')::uuid LOOP
    UPDATE public.results r SET status=next_status,
      rejection_reason=CASE WHEN _action='reject' THEN item->>'reason' ELSE r.rejection_reason END
    WHERE r.id=(item->>'id')::uuid AND r.organization_id=lab AND r.status=_stage
      AND r.updated_at=(item->>'expectedUpdatedAt')::timestamptz
      AND EXISTS (SELECT 1 FROM public.samples s WHERE s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id);
    GET DIAGNOSTICS affected = ROW_COUNT;
    IF affected<>1 THEN
      RAISE EXCEPTION 'Review conflict: result changed or is not authorized. No batch changes committed.' USING ERRCODE='PT409';
    END IF;
    changed:=changed+1;
  END LOOP;
  RETURN changed;
END;
$$;

-- Last definition: 20261212223700_mass_balance_and_calculated_correction.sql
CREATE OR REPLACE FUNCTION public.reopen_approved_result(
  _project_id uuid, _result_id uuid, _expected_updated_at timestamptz,
  _expected_approved_at timestamptz, _reason text
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  project_row public.projects%ROWTYPE;
  target public.results%ROWTYPE;
  sample_row public.samples%ROWTYPE;
  reason text := btrim(_reason);
BEGIN
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'Correction requires read committed isolation' USING ERRCODE='25001';
  END IF;
  IF actor IS NULL OR lab IS NULL OR NOT public.has_role(actor,'qa_officer') THEN
    RAISE EXCEPTION 'Authorized QA role required' USING ERRCODE='42501';
  END IF;
  IF reason IS NULL OR reason='' OR length(reason)>2000 OR _expected_updated_at IS NULL OR _expected_approved_at IS NULL THEN
    RAISE EXCEPTION 'Correction reason and result versions required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO project_row FROM public.projects p
    WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  IF project_row.status IS DISTINCT FROM 'active' OR project_row.results_issued_date IS NOT NULL
     OR project_row.released_at IS NOT NULL THEN
    RAISE EXCEPTION 'Released or inactive project cannot be reopened' USING ERRCODE='42501';
  END IF;
  SELECT r.* INTO target FROM public.results r
    JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id
    WHERE r.id=_result_id AND r.organization_id=lab FOR UPDATE OF r;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory result access required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT sample_row FROM public.samples WHERE id=target.sample_id AND organization_id=lab;
  IF sample_row.status='released' OR target.entered_by IS NULL
     OR target.entered_by=actor THEN
    RAISE EXCEPTION 'Result is not eligible for pre-release correction' USING ERRCODE='42501';
  END IF;
  IF target.status<>'approved' OR target.updated_at IS DISTINCT FROM _expected_updated_at
     OR target.approved_at IS DISTINCT FROM _expected_approved_at THEN
    RAISE EXCEPTION 'Approval changed; refresh before correction' USING ERRCODE='PT409';
  END IF;
  -- Unknown historical calculated values have no safe dependency graph.
  IF EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=target.sample_id AND r.is_calculated IS TRUE
    AND r.calculation_provenance_id IS NULL AND nullif(btrim(r.entered_value),'') IS NOT NULL) THEN
    RAISE EXCEPTION 'Unverified historical calculated dependencies require reconciliation' USING ERRCODE='23514';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.parameter_configs c
    JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
    JOIN public.user_roles ur ON ur.organization_id=lab AND ur.user_id=target.entered_by
    JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=lab
    WHERE c.id=target.parameter_config_id AND c.organization_id=lab
      AND ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst')
      AND ((p.department_id IS NOT NULL AND ur.department_id=p.department_id
            AND EXISTS (SELECT 1 FROM public.departments d WHERE d.id=p.department_id AND d.organization_id=lab))
        OR (p.department_id IS NULL AND ur.department_id IS NULL
            AND (ur.lab_section=p.lab_section OR (ur.lab_section IS NULL AND ur.role::text=p.lab_section::text||'_analyst'))))
  ) THEN
    RAISE EXCEPTION 'Original analyst is no longer assigned; controlled reassignment required' USING ERRCODE='23514';
  END IF;
  -- QA may also reopen a previously approved computed output directly.
  -- Recalculation is mandatory; preserve both approval and calculation evidence.
  IF target.is_calculated IS TRUE THEN
    IF target.calculation_provenance_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.result_calculation_provenance p WHERE p.id=target.calculation_provenance_id
       AND p.result_id=target.id AND p.organization_id=lab AND p.sample_id=target.sample_id
    ) OR NOT EXISTS (
      SELECT 1 FROM public.result_approval_snapshots a WHERE a.result_id=target.id AND a.organization_id=lab
       AND a.sample_id=target.sample_id AND a.approved_at=target.approved_at AND a.approved_by=target.approved_by
       AND a.analytical_value->>'calculation_provenance_id'=target.calculation_provenance_id::text
    ) THEN RAISE EXCEPTION 'Calculated approval evidence requires reconciliation' USING ERRCODE='23514'; END IF;
    UPDATE public.results SET status='draft',calculation_provenance_id=NULL,
     entered_value=NULL,canonical_value=NULL,entered_unit=NULL,canonical_unit=NULL,qualifier=NULL,is_below_mdl=false,entered_at=NULL,
     previous_value=target.entered_value,revision_number=coalesce(target.revision_number,0)+1,
     revision_reason=reason,rejection_reason=reason,rejected_by=actor,rejected_at=clock_timestamp(),
     reviewed_by=NULL,reviewed_at=NULL,review_notes=NULL,approved_by=NULL,approved_at=NULL,approval_notes=NULL,updated_at=clock_timestamp()
     WHERE id=target.id AND organization_id=lab;
    UPDATE public.samples SET status='in_progress' WHERE id=sample_row.id AND organization_id=lab AND status='completed';
    RETURN;
  END IF;
  -- Serialize with release via the existing project lock. Invalidate every
  -- current computed output that references this measured approval.
  UPDATE public.results r SET status='draft',calculation_provenance_id=NULL,
    entered_value=NULL,canonical_value=NULL,entered_unit=NULL,canonical_unit=NULL,qualifier=NULL,is_below_mdl=false,entered_at=NULL,
    previous_value=r.entered_value,revision_number=coalesce(r.revision_number,0)+1,
    revision_reason='Calculated result invalidated by measured-input correction',
    rejection_reason='Calculated result invalidated by measured-input correction',rejected_by=actor,rejected_at=clock_timestamp(),
    reviewed_by=NULL,reviewed_at=NULL,review_notes=NULL,approved_by=NULL,approved_at=NULL,approval_notes=NULL,updated_at=clock_timestamp()
  FROM public.result_calculation_provenance p
  WHERE r.calculation_provenance_id=p.id AND r.id=p.result_id AND r.sample_id=target.sample_id AND r.organization_id=lab
    AND p.organization_id=lab AND p.input_snapshots @> jsonb_build_array(jsonb_build_object('result_id',target.id));
  UPDATE public.results SET
    status='draft', previous_value=target.entered_value,
    revision_number=coalesce(target.revision_number,0)+1,
    revision_reason=reason, rejection_reason=reason, rejected_by=actor,
    rejected_at=clock_timestamp(), reviewed_by=NULL, reviewed_at=NULL, review_notes=NULL,
    approved_by=NULL, approved_at=NULL, approval_notes=NULL, updated_at=clock_timestamp()
    WHERE id=target.id AND organization_id=lab;
  UPDATE public.samples SET status='in_progress'
    WHERE id=sample_row.id AND organization_id=lab AND status='completed';
END;
$$;

-- Last definition: 20261213020500_reserve_calculation_methods.sql
CREATE OR REPLACE FUNCTION public.persist_hardness_result(_project_id uuid,_result_id uuid,_expected_updated_at timestamptz)
RETURNS numeric LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
 target public.results%ROWTYPE; project_row public.projects%ROWTYPE; sample_row public.samples%ROWTYPE;
 cfg public.parameter_configs%ROWTYPE; param public.parameters%ROWTYPE; meth public.methods%ROWTYPE;
 rule public.calculation_rule_configs%ROWTYPE;
 src public.results%ROWTYPE; snap public.result_approval_snapshots%ROWTYPE;
 src_cfg public.parameter_configs%ROWTYPE; src_param public.parameters%ROWTYPE;
 input_ids uuid[]; element text; required_elements text[]; source_snapshots jsonb:='[]'::jsonb;
 concentration numeric; calculated numeric:=0; proof_id uuid;
 output_aliases text[]; target_units text[]:=ARRAY['mg/L as CaCO₃','mg/L as CaCO3']; target_decimals integer:=1;
 formula text:='hardness-v1'; src_aliases text[]; opposite_aliases text[]; allowed_units text[]; val jsonb; meta jsonb;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Calculation requires read committed isolation' USING ERRCODE='25001'; END IF;
 IF actor IS NULL OR lab IS NULL OR _expected_updated_at IS NULL THEN RAISE EXCEPTION 'Authenticated laboratory analyst and result version required' USING ERRCODE='42501'; END IF;
 SELECT * INTO project_row FROM public.projects WHERE id=_project_id AND organization_id=lab FOR NO KEY UPDATE;
 IF NOT FOUND OR project_row.status IS DISTINCT FROM 'active' OR project_row.released_at IS NOT NULL OR project_row.results_issued_date IS NOT NULL THEN
  RAISE EXCEPTION 'Unreleased active laboratory project required' USING ERRCODE='42501';
 END IF;
 SELECT r.* INTO target FROM public.results r JOIN public.samples s ON s.id=r.sample_id
  AND s.organization_id=lab AND s.project_id=_project_id WHERE r.id=_result_id AND r.organization_id=lab FOR UPDATE OF r;
 IF NOT FOUND OR NOT public.result_department_role(target.parameter_config_id,false) THEN
  RAISE EXCEPTION 'Assigned analyst required' USING ERRCODE='42501';
 END IF;
 IF target.status<>'draft' OR target.updated_at IS DISTINCT FROM _expected_updated_at
  OR (target.is_calculated AND target.entered_by IS DISTINCT FROM actor)
  OR (NOT target.is_calculated AND (nullif(btrim(target.entered_value),'') IS NOT NULL OR target.canonical_value IS NOT NULL))
  OR (target.is_calculated AND target.calculation_provenance_id IS NULL AND nullif(btrim(target.entered_value),'') IS NOT NULL) THEN
   RAISE EXCEPTION 'Target changed, is not an editable calculation draft, or contains measured data' USING ERRCODE='PT409';
 END IF;
 SELECT * INTO STRICT sample_row FROM public.samples WHERE id=target.sample_id AND organization_id=lab;
 IF sample_row.status='released' OR sample_row.matrix::text NOT IN ('surface_water','groundwater','stormwater','borehole_water','wastewater') THEN
  RAISE EXCEPTION 'Unsupported sample matrix or released sample' USING ERRCODE='23514';
 END IF;
 SELECT * INTO STRICT cfg FROM public.parameter_configs WHERE id=target.parameter_config_id AND organization_id=lab FOR SHARE;
 SELECT * INTO STRICT param FROM public.parameters WHERE id=cfg.parameter_id AND organization_id=lab FOR SHARE;
 SELECT * INTO STRICT meth FROM public.methods WHERE id=cfg.method_id AND organization_id=lab FOR SHARE;
 CASE meth.code
  WHEN 'CALC_TH' THEN required_elements:=ARRAY['Ca','Mg']; output_aliases:=ARRAY['total hardness','th','hardness'];
  WHEN 'CALC_CA_H' THEN required_elements:=ARRAY['Ca']; output_aliases:=ARRAY['ca hardness','calcium hardness'];
  WHEN 'CALC_MG_H' THEN required_elements:=ARRAY['Mg']; output_aliases:=ARRAY['mg hardness','magnesium hardness'];
  WHEN 'CALC_TDS_CHECK' THEN required_elements:=ARRAY['TS','TSS']; output_aliases:=ARRAY['tds (calc)','tds calc','calculated total dissolved solids']; target_units:=ARRAY['mg/L']; target_decimals:=0; formula:='mass-balance-v1';
  WHEN 'CALC_TS_CHECK' THEN required_elements:=ARRAY['TSS','TDS']; output_aliases:=ARRAY['ts (calc)','ts calc','calculated total solids']; target_units:=ARRAY['mg/L']; target_decimals:=0; formula:='mass-balance-v1';
  WHEN 'CALC_ORG_N' THEN required_elements:=ARRAY['TKN','NH3-N']; output_aliases:=ARRAY['org-n','organic nitrogen']; target_units:=ARRAY['mg/L as N']; target_decimals:=2; formula:='mass-balance-v1';
  WHEN 'CALC_TN' THEN required_elements:=ARRAY['TKN','NO3-N','NO2-N']; output_aliases:=ARRAY['tn','total nitrogen']; target_units:=ARRAY['mg/L as N']; target_decimals:=2; formula:='mass-balance-v1';
  ELSE RAISE EXCEPTION 'Method is not an authorized fixed calculation' USING ERRCODE='23514';
 END CASE;
 IF cfg.matrix IS DISTINCT FROM sample_row.matrix OR param.result_type<>'numeric'
  OR NOT coalesce(lower(btrim(param.abbreviation))=ANY(output_aliases) AND lower(btrim(param.name))=ANY(output_aliases),false)
  OR NOT coalesce(cfg.canonical_unit=ANY(target_units),false) OR cfg.decimal_places IS DISTINCT FROM target_decimals THEN
  RAISE EXCEPTION 'Calculation target must have matching matrix, analyte, unit and rule precision' USING ERRCODE='23514';
 END IF;
 IF (SELECT count(*) FROM public.calculation_rule_configs WHERE organization_id=lab AND rule_id=meth.code)<>1 THEN
  RAISE EXCEPTION 'Missing or ambiguous calculation rule configuration' USING ERRCODE='23514';
 END IF;
 SELECT * INTO rule FROM public.calculation_rule_configs WHERE organization_id=lab AND rule_id=meth.code FOR SHARE;
 IF NOT FOUND OR NOT rule.enabled OR rule.overrides->'persist_authorized' IS DISTINCT FROM '1'::jsonb THEN
  RAISE EXCEPTION 'Laboratory has not explicitly authorized persistence for this rule' USING ERRCODE='23514';
 END IF;
 FOREACH element IN ARRAY required_elements LOOP
  CASE element
   WHEN 'Ca' THEN src_aliases:=ARRAY['ca','calcium','ca2+']; opposite_aliases:=ARRAY['mg','magnesium','mg2+']; allowed_units:=ARRAY['mg/L','mg/L as Ca'];
   WHEN 'Mg' THEN src_aliases:=ARRAY['mg','magnesium','mg2+']; opposite_aliases:=ARRAY['ca','calcium','ca2+']; allowed_units:=ARRAY['mg/L','mg/L as Mg'];
   WHEN 'TS' THEN src_aliases:=ARRAY['ts','total solids']; opposite_aliases:=ARRAY['tss','total suspended solids','tds','total dissolved solids']; allowed_units:=ARRAY['mg/L'];
   WHEN 'TSS' THEN src_aliases:=ARRAY['tss','total suspended solids']; opposite_aliases:=ARRAY['ts','total solids','tds','total dissolved solids']; allowed_units:=ARRAY['mg/L'];
   WHEN 'TDS' THEN src_aliases:=ARRAY['tds','total dissolved solids']; opposite_aliases:=ARRAY['ts','total solids','tss','total suspended solids']; allowed_units:=ARRAY['mg/L'];
   WHEN 'TKN' THEN src_aliases:=ARRAY['tkn','total kjeldahl nitrogen']; opposite_aliases:=ARRAY['tn','total nitrogen','org-n','organic nitrogen','nh3-n','nh4-n','ammonia','ammonium','ammonia-nitrogen','ammonium-nitrogen','ammonia as n','ammonium as n','nh3','nh4','no3-n','nitrate','nitrate-nitrogen','nitrate as n','no3','nitrate as no3','no2-n','nitrite','nitrite-nitrogen','nitrite as n','no2','nitrite as no2']; allowed_units:=ARRAY['mg/L as N'];
   WHEN 'NH3-N' THEN src_aliases:=ARRAY['nh3-n','nh4-n','ammonia','ammonium','ammonia-nitrogen','ammonium-nitrogen','ammonia as n','ammonium as n','nh3','nh4']; opposite_aliases:=ARRAY['tkn','total kjeldahl nitrogen','tn','total nitrogen','org-n','organic nitrogen','no3-n','nitrate','nitrate-nitrogen','nitrate as n','no3','nitrate as no3','no2-n','nitrite','nitrite-nitrogen','nitrite as n','no2','nitrite as no2','nh3','nh4']; allowed_units:=ARRAY['mg/L as N'];
   WHEN 'NO3-N' THEN src_aliases:=ARRAY['no3-n','nitrate','nitrate-nitrogen','nitrate as n','no3','nitrate as no3']; opposite_aliases:=ARRAY['tkn','total kjeldahl nitrogen','tn','total nitrogen','org-n','organic nitrogen','nh3-n','nh4-n','ammonia','ammonium','ammonia-nitrogen','ammonium-nitrogen','ammonia as n','ammonium as n','nh3','nh4','no2-n','nitrite','nitrite-nitrogen','nitrite as n','no2','nitrite as no2','no3','nitrate as no3']; allowed_units:=ARRAY['mg/L as N'];
   WHEN 'NO2-N' THEN src_aliases:=ARRAY['no2-n','nitrite','nitrite-nitrogen','nitrite as n','no2','nitrite as no2']; opposite_aliases:=ARRAY['tkn','total kjeldahl nitrogen','tn','total nitrogen','org-n','organic nitrogen','nh3-n','nh4-n','ammonia','ammonium','ammonia-nitrogen','ammonium-nitrogen','ammonia as n','ammonium as n','nh3','nh4','no3-n','nitrate','nitrate-nitrogen','nitrate as n','no3','nitrate as no3','no2','nitrite as no2']; allowed_units:=ARRAY['mg/L as N'];
   ELSE RAISE EXCEPTION 'Unsupported calculation input' USING ERRCODE='23514';
  END CASE;
  -- Select across the full sample, not an analyst's filtered UI. Ambiguous
  -- methods or duplicate candidates are deliberately withheld.
  SELECT array_agg(r.id ORDER BY r.id) INTO input_ids FROM public.results r
   JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=lab AND c.matrix=sample_row.matrix
   JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
   WHERE r.sample_id=target.sample_id AND r.organization_id=lab AND r.is_calculated IS NOT TRUE AND r.id<>target.id
    AND (lower(btrim(p.abbreviation))=ANY(src_aliases) OR lower(btrim(p.name))=ANY(src_aliases));
  IF coalesce(cardinality(input_ids),0)<>1 THEN RAISE EXCEPTION 'Missing or ambiguous measured calculation input' USING ERRCODE='23514'; END IF;
  SELECT * INTO STRICT src FROM public.results WHERE id=input_ids[1] AND organization_id=lab FOR SHARE;
  IF src.status<>'approved' OR src.entered_by IS DISTINCT FROM actor OR NOT public.result_department_role(src.parameter_config_id,false) THEN
   RAISE EXCEPTION 'Calculation inputs require the same assigned analyst and independent approval' USING ERRCODE='23514';
  END IF;
  SELECT * INTO STRICT src_cfg FROM public.parameter_configs WHERE id=src.parameter_config_id AND organization_id=lab FOR SHARE;
  SELECT * INTO STRICT src_param FROM public.parameters WHERE id=src_cfg.parameter_id AND organization_id=lab FOR SHARE;
  IF src_param.department_id IS DISTINCT FROM param.department_id
   OR (param.department_id IS NULL AND src_param.lab_section IS DISTINCT FROM param.lab_section)
   OR src_param.result_type<>'numeric'
   OR lower(btrim(src_param.abbreviation))=ANY(opposite_aliases) OR lower(btrim(src_param.name))=ANY(opposite_aliases)
   OR source_snapshots @> jsonb_build_array(jsonb_build_object('result_id',src.id)) THEN
   RAISE EXCEPTION 'Calculation inputs must be distinct, unambiguous numeric results in the same department' USING ERRCODE='23514';
  END IF;
  SELECT * INTO snap FROM public.result_approval_snapshots
    WHERE result_id=src.id AND approved_at=src.approved_at AND approved_by=src.approved_by
      AND organization_id=lab AND sample_id=src.sample_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Measured input has no approval snapshot' USING ERRCODE='23514'; END IF;
  val:=snap.analytical_value; meta:=snap.metadata;
  IF meta->>'parameter_config_id' IS DISTINCT FROM src.parameter_config_id::text
   OR meta->>'parameter_id' IS DISTINCT FROM src_cfg.parameter_id::text
   OR coalesce(lower(btrim(meta->>'parameter_abbr'))=ANY(opposite_aliases),false)
   OR coalesce(lower(btrim(meta->>'parameter_name'))=ANY(opposite_aliases),false)
   OR meta->>'matrix' IS DISTINCT FROM sample_row.matrix::text
   OR NOT coalesce((lower(btrim(meta->>'parameter_abbr'))=ANY(src_aliases) OR lower(btrim(meta->>'parameter_name'))=ANY(src_aliases)),false)
   OR NOT coalesce((meta->>'canonical_unit')=ANY(allowed_units),false)
   OR left(upper(btrim(coalesce(meta->>'method_code',''))),5)='CALC_'
   OR val->>'canonical_unit' IS DISTINCT FROM meta->>'canonical_unit'
   OR val->>'entered_unit' IS DISTINCT FROM meta->>'canonical_unit'
   OR val->>'qualifier' IS NOT NULL OR val->'is_below_mdl' IS DISTINCT FROM 'false'::jsonb
   OR val->'is_calculated' IS DISTINCT FROM 'false'::jsonb
   OR jsonb_typeof(val->'canonical_value') IS DISTINCT FROM 'number'
   OR jsonb_typeof(meta->'mdl') IS DISTINCT FROM 'number' OR jsonb_typeof(meta->'loq') IS DISTINCT FROM 'number'
   OR NOT coalesce((val->>'entered_value') ~ '^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$',false) THEN
    RAISE EXCEPTION 'Input is censored, unverified, ambiguous or on an unsupported reporting basis' USING ERRCODE='23514';
  END IF;
  concentration:=(val->>'canonical_value')::numeric;
  IF concentration<0 OR concentration>9007199254740991 OR concentration IS DISTINCT FROM (val->>'entered_value')::numeric
   OR (meta->>'mdl')::numeric<0 OR (meta->>'loq')::numeric<(meta->>'mdl')::numeric
   OR concentration<greatest((meta->>'mdl')::numeric,(meta->>'loq')::numeric) THEN
   RAISE EXCEPTION 'Calculation input is not a quantified matching concentration' USING ERRCODE='23514';
  END IF;
  calculated:=calculated+concentration*CASE
    WHEN element='Ca' THEN 2.497 WHEN element='Mg' THEN 4.118
    WHEN meth.code='CALC_TDS_CHECK' AND element='TSS' THEN -1
    WHEN meth.code='CALC_ORG_N' AND element='NH3-N' THEN -1
    ELSE 1 END;
  source_snapshots:=source_snapshots||jsonb_build_array(jsonb_build_object('element',element,'result_id',src.id,
   'approved_at',snap.approved_at,'approved_by',snap.approved_by,'metadata',meta,'analytical_value',val));
 END LOOP;
 IF calculated<0 THEN RAISE EXCEPTION 'Negative mass balance is not a reportable calculation' USING ERRCODE='23514'; END IF;
 calculated:=round(calculated,target_decimals);
 IF calculated>9007199254740991 OR cfg.mdl<0 OR cfg.loq<cfg.mdl OR calculated<greatest(cfg.mdl,cfg.loq)
    OR (cfg.min_value IS NOT NULL AND calculated<cfg.min_value) OR (cfg.max_value IS NOT NULL AND calculated>cfg.max_value) THEN
  RAISE EXCEPTION 'Calculated value is outside authorized target reporting limits' USING ERRCODE='23514';
 END IF;
 INSERT INTO public.result_calculation_provenance(result_id,organization_id,sample_id,rule_id,formula_version,
  rule_config,target_metadata,input_snapshots,output_value,output_unit,calculated_by)
 VALUES(target.id,lab,target.sample_id,meth.code,formula,to_jsonb(rule),
  jsonb_build_object('config',to_jsonb(cfg),'parameter',to_jsonb(param),'method',to_jsonb(meth)),
  source_snapshots,calculated,cfg.canonical_unit,actor) RETURNING id INTO proof_id;
 UPDATE public.results SET is_calculated=true,calculation_provenance_id=proof_id,
  entered_value=calculated::text,canonical_value=calculated,entered_unit=cfg.canonical_unit,canonical_unit=cfg.canonical_unit,
  qualifier=NULL,is_below_mdl=false,entered_by=actor,entered_at=clock_timestamp(),updated_at=clock_timestamp()
  WHERE id=target.id AND organization_id=lab;
 RETURN calculated;
END;
$$;

-- Last definition: 20261212193500_first_certificate_issuance.sql
CREATE OR REPLACE FUNCTION public.store_first_certificate(_actor uuid,_project_id uuid,_include_calculated boolean,_manifest text,_pdf_base64 text)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 source jsonb;
 existing public.issued_certificates%ROWTYPE;
 pdf bytea;
BEGIN
 -- Serialize concurrent issuance. The original may never be replaced.
 PERFORM 1 FROM public.projects p JOIN public.profiles pr ON pr.organization_id=p.organization_id
  WHERE p.id=_project_id AND pr.id=_actor FOR NO KEY UPDATE OF p;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project unavailable' USING ERRCODE='42501'; END IF;
 source:=public.certificate_source(_actor,_project_id,_include_calculated)::jsonb;
 SELECT * INTO existing FROM public.issued_certificates WHERE project_id=_project_id;
 IF FOUND THEN
   RAISE EXCEPTION 'Certificate already issued; retrieve the stored original' USING ERRCODE='23505';
 END IF;
 IF _manifest IS NULL OR source IS DISTINCT FROM _manifest::jsonb THEN
   RAISE EXCEPTION 'Certificate evidence changed; regenerate from current evidence' USING ERRCODE='PT409';
 END IF;
 IF _pdf_base64 IS NULL OR length(_pdf_base64)>14000000 THEN
   RAISE EXCEPTION 'Invalid certificate artifact size' USING ERRCODE='22023';
 END IF;
 pdf:=decode(_pdf_base64,'base64');
 IF octet_length(pdf)<8 OR octet_length(pdf)>10000000 OR substring(pdf FROM 1 FOR 5)<>convert_to('%PDF-','UTF8') THEN
   RAISE EXCEPTION 'Invalid certificate PDF' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.issued_certificates(project_id,organization_id,certificate_number,release_date,issued_by,issuer_name,manifest,pdf_bytes)
 VALUES(_project_id,(source->>'organization_id')::uuid,source->>'certificate_number',
   (source->>'release_date')::date,_actor,source->>'issuer_name',source,pdf);
 RETURN source->>'certificate_number';
END;
$$;

-- Last definition: 20261212233500_certificate_scope_amendments.sql
CREATE OR REPLACE FUNCTION public.certificate_amendment_source(
 _actor uuid,_project_id uuid,_include_calculated boolean,_expected_version integer,_reason text
) RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 original public.issued_certificates%ROWTYPE;
 latest public.issued_certificate_amendments%ROWTYPE;
 prior jsonb;
 full_source jsonb;
 selected_source jsonb;
 current_version integer;
 normalized_reason text:=btrim(_reason);
 result jsonb;
BEGIN
 IF _expected_version IS NULL OR _expected_version NOT BETWEEN 1 AND 999
    OR normalized_reason IS NULL OR length(normalized_reason) NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'Current certificate version and amendment reason required' USING ERRCODE='22023';
 END IF;
 -- The existing source RPC verifies a named current QA officer, tenant,
 -- complete released approvals and the explicit inclusion decision.
 selected_source:=public.certificate_source(_actor,_project_id,_include_calculated)::jsonb;
 full_source:=CASE WHEN _include_calculated THEN selected_source
   ELSE public.certificate_source(_actor,_project_id,true)::jsonb END;
 SELECT * INTO original FROM public.issued_certificates
   WHERE project_id=_project_id AND organization_id=(selected_source->>'organization_id')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Original issued certificate required' USING ERRCODE='23514'; END IF;
 SELECT * INTO latest FROM public.issued_certificate_amendments
   WHERE project_id=_project_id AND organization_id=original.organization_id
   ORDER BY version DESC LIMIT 1;
 current_version:=coalesce(latest.version,1);
 prior:=coalesce(latest.manifest,original.manifest);
 IF current_version<>_expected_version THEN
   RAISE EXCEPTION 'Certificate version changed; retrieve the latest before amendment' USING ERRCODE='PT409';
 END IF;
 IF prior->'include_calculated' IS NOT DISTINCT FROM to_jsonb(_include_calculated) THEN
   RAISE EXCEPTION 'No reporting scope change requested' USING ERRCODE='23514';
 END IF;
 -- Every previously published result must still match its original approved
 -- evidence exactly, even if omitted in the new version. The measured set
 -- may not change. No mutable analytical configuration is used.
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(full_source->'results') AS candidate(v)
    WHERE v->'analytical_value'->>'is_calculated'='true') THEN
   RAISE EXCEPTION 'No calculated result scope to amend' USING ERRCODE='23514';
 END IF;
 IF original.release_date IS DISTINCT FROM (full_source->>'release_date')::date
   OR EXISTS (SELECT 1 FROM jsonb_array_elements(original.manifest->'results') AS oldrow(v)
      WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(full_source->'results') AS newrow(v) WHERE newrow.v=oldrow.v))
   OR EXISTS (SELECT 1 FROM public.issued_certificate_amendments a
      CROSS JOIN LATERAL jsonb_array_elements(a.manifest->'results') AS oldrow(v)
      WHERE a.project_id=_project_id AND a.organization_id=original.organization_id
      AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(full_source->'results') AS newrow(v) WHERE newrow.v=oldrow.v))
   OR (SELECT coalesce(jsonb_agg(v ORDER BY v->>'result_id'),'[]'::jsonb)
       FROM jsonb_array_elements(original.manifest->'results') AS item(v)
       WHERE v->'analytical_value'->>'is_calculated'='false')
      IS DISTINCT FROM
      (SELECT coalesce(jsonb_agg(v ORDER BY v->>'result_id'),'[]'::jsonb)
       FROM jsonb_array_elements(full_source->'results') AS item(v)
       WHERE v->'analytical_value'->>'is_calculated'='false') THEN
   RAISE EXCEPTION 'Released analytical evidence differs from issued record; separate correction required' USING ERRCODE='23514';
 END IF;
 -- Freeze original lab/client/project metadata, release date and number.
 -- Only reporting scope, the current named authorizer and amendment fields
 -- may differ; actual analytical data come from immutable approval snapshots.
 result:=original.manifest || jsonb_build_object(
   'version',current_version+1,'amends_version',current_version,
   'original_certificate_number',original.certificate_number,
   'amendment_reason',normalized_reason,
   'amendment_date',(statement_timestamp() AT TIME ZONE 'Africa/Lagos')::date,
   'issuer_id',_actor,'issuer_name',selected_source->>'issuer_name',
   'include_calculated',_include_calculated,
   'excluded_calculated_count',selected_source->'excluded_calculated_count',
   'results',selected_source->'results');
 IF octet_length(result::text)>5000000 THEN
   RAISE EXCEPTION 'Amended certificate source too large' USING ERRCODE='54000';
 END IF;
 RETURN result::text;
END;
$$;

-- Last definition: 20261212233500_certificate_scope_amendments.sql
CREATE OR REPLACE FUNCTION public.store_certificate_amendment(
 _actor uuid,_project_id uuid,_include_calculated boolean,_expected_version integer,_reason text,_manifest text,_pdf_base64 text
) RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE source jsonb; pdf bytea;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Certificate amendment requires read committed isolation' USING ERRCODE='25001';
 END IF;
 -- Same project lock as first issuance; stale concurrent amendment fails.
 PERFORM 1 FROM public.projects p JOIN public.profiles pr ON pr.organization_id=p.organization_id
   WHERE p.id=_project_id AND pr.id=_actor FOR NO KEY UPDATE OF p;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project unavailable' USING ERRCODE='42501'; END IF;
 source:=public.certificate_amendment_source(_actor,_project_id,_include_calculated,_expected_version,_reason)::jsonb;
 IF _manifest IS NULL OR source IS DISTINCT FROM _manifest::jsonb THEN
   RAISE EXCEPTION 'Amendment evidence changed; regenerate' USING ERRCODE='PT409';
 END IF;
 IF _pdf_base64 IS NULL OR length(_pdf_base64)>14000000 THEN
   RAISE EXCEPTION 'Invalid certificate artifact size' USING ERRCODE='22023';
 END IF;
 pdf:=decode(_pdf_base64,'base64');
 IF octet_length(pdf)<8 OR octet_length(pdf)>10000000 OR substring(pdf FROM 1 FOR 5)<>convert_to('%PDF-','UTF8') THEN
   RAISE EXCEPTION 'Invalid certificate PDF' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.issued_certificate_amendments(project_id,organization_id,version,amends_version,issued_by,issuer_name,reason,manifest,pdf_bytes)
 VALUES(_project_id,(source->>'organization_id')::uuid,(source->>'version')::integer,_expected_version,
   _actor,source->>'issuer_name',source->>'amendment_reason',source,pdf);
 RETURN source->>'certificate_number';
END;
$$;

-- Last definition: 20261213004500_atomic_department_submission.sql
CREATE OR REPLACE FUNCTION public.submit_draft_results(_project_id uuid,_department_id uuid,_items jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $$
DECLARE
 actor uuid:=auth.uid();
 lab uuid:=public.get_my_org_id();
 legacy_section text;
 item jsonb;
 affected integer;
 submitted integer:=0;
BEGIN
 IF actor IS NULL OR lab IS NULL OR _project_id IS NULL OR _department_id IS NULL THEN
   RAISE EXCEPTION 'Laboratory and department login required' USING ERRCODE='42501';
 END IF;
 SELECT replace(d.slug,'-','_') INTO legacy_section FROM public.departments d
 WHERE d.id=_department_id AND d.organization_id=lab;
 IF NOT FOUND THEN
   RAISE EXCEPTION 'Laboratory department unavailable' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(_items) IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Invalid submission batch' USING ERRCODE='22023';
 END IF;
 IF jsonb_array_length(_items) NOT BETWEEN 1 AND 5000 THEN
   RAISE EXCEPTION 'Select 1 to 5000 drafts' USING ERRCODE='22023';
 END IF;
 IF EXISTS (SELECT 1 FROM jsonb_array_elements(_items) e WHERE
     jsonb_typeof(e) IS DISTINCT FROM 'object'
     OR jsonb_typeof(e->'id') IS DISTINCT FROM 'string'
     OR jsonb_typeof(e->'expectedUpdatedAt') IS DISTINCT FROM 'string') THEN
   RAISE EXCEPTION 'Invalid submission item' USING ERRCODE='22023';
 END IF;
 IF (SELECT count(DISTINCT (e->>'id')::uuid) FROM jsonb_array_elements(_items) e)<>jsonb_array_length(_items) THEN
   RAISE EXCEPTION 'Duplicate submission result' USING ERRCODE='22023';
 END IF;
 FOR item IN SELECT e FROM jsonb_array_elements(_items) e ORDER BY (e->>'id')::uuid LOOP
   UPDATE public.results r SET status='pending_review'
   WHERE r.id=(item->>'id')::uuid AND r.organization_id=lab
     AND r.status='draft' AND r.entered_by=actor AND nullif(btrim(r.entered_value),'') IS NOT NULL
     AND r.updated_at=(item->>'expectedUpdatedAt')::timestamptz
     AND EXISTS (SELECT 1 FROM public.samples s
       WHERE s.id=r.sample_id AND s.organization_id=lab AND s.project_id=_project_id)
     AND EXISTS (SELECT 1 FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
       WHERE c.id=r.parameter_config_id AND c.organization_id=lab AND
         (p.department_id=_department_id OR (p.department_id IS NULL AND legacy_section IN ('wet_chemistry','instrumentation','microbiology')
           AND p.lab_section::text=legacy_section)));
   GET DIAGNOSTICS affected=ROW_COUNT;
   IF affected<>1 THEN
     RAISE EXCEPTION 'Submission conflict: a draft changed or is not yours. No submission changes committed.' USING ERRCODE='PT409';
   END IF;
   submitted:=submitted+1;
 END LOOP;
 RETURN submitted;
END;
$$;

-- Last definition: 20261213051000_atomic_sample_registration.sql
CREATE OR REPLACE FUNCTION public.register_samples_with_tests(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_samples jsonb,_config_ids uuid[]
) RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $$
DECLARE
 actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
 item jsonb; sample_row public.samples%ROWTYPE; new_id uuid; created_ids uuid[]:=ARRAY[]::uuid[];
 result_count integer; total_results integer:=0; status_now text; selected_matrix_ids jsonb; assigned_ids uuid[]; expected_ids uuid[];
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Registration requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Laboratory registration role required' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(_samples) IS DISTINCT FROM 'array' OR coalesce(cardinality(_config_ids),0) NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'Samples and test configurations are required' USING ERRCODE='22023';
 END IF;
 IF jsonb_array_length(_samples) NOT BETWEEN 1 AND 500 OR
    (SELECT count(DISTINCT id) FROM unnest(_config_ids) AS u(id))<>cardinality(_config_ids) THEN
   RAISE EXCEPTION 'Invalid registration batch size or duplicate test selection' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab
    AND p.status='active' AND p.results_issued_date IS NULL AND p.released_at IS NULL) THEN
   RAISE EXCEPTION 'Active unreleased laboratory project required' USING ERRCODE='42501';
 END IF;
 IF (SELECT count(*) FROM public.parameter_configs c WHERE c.organization_id=lab AND c.id=ANY(_config_ids)
      AND EXISTS (SELECT 1 FROM jsonb_array_elements(_samples) AS a(v) WHERE a.v->>'matrix'=c.matrix::text))<>cardinality(_config_ids) THEN
   RAISE EXCEPTION 'Unavailable or unrelated test configuration' USING ERRCODE='23514';
 END IF;
 SELECT jsonb_object_agg(matrix_name,ids) INTO selected_matrix_ids FROM (
   SELECT c.matrix::text AS matrix_name,to_jsonb(array_agg(c.id ORDER BY c.id)) AS ids
   FROM public.parameter_configs c WHERE c.organization_id=lab AND c.id=ANY(_config_ids)
   GROUP BY c.matrix
 ) AS chosen;
 FOR item IN SELECT value FROM jsonb_array_elements(_samples) LOOP
   IF jsonb_typeof(item) IS DISTINCT FROM 'object' THEN
     RAISE EXCEPTION 'Invalid sample record' USING ERRCODE='22023';
   END IF;
   SELECT * INTO sample_row FROM jsonb_populate_record(NULL::public.samples,item);
   IF sample_row.project_id IS DISTINCT FROM _project_id OR nullif(btrim(sample_row.sample_id),'') IS NULL
      OR nullif(btrim(sample_row.field_id),'') IS NULL OR sample_row.matrix IS NULL
      OR sample_row.collection_date IS NULL OR coalesce(sample_row.container_count,1)<1 THEN
     RAISE EXCEPTION 'Required sample metadata is missing or inconsistent' USING ERRCODE='23514';
   END IF;
   -- Preserve the established project/sample_id unique constraint. Field IDs
   -- can repeat across physical depth specimens, laboratory IDs cannot.
   IF EXISTS (SELECT 1 FROM public.samples s WHERE s.project_id=_project_id
      AND s.organization_id=lab AND s.sample_id=btrim(sample_row.sample_id)) THEN
     RAISE EXCEPTION 'Sample ID already registered; refresh and retry' USING ERRCODE='PT409';
   END IF;
   -- Existing child trigger locks the project before INSERT. All following
   -- checks see committed previous registrants and the transaction rolls back
   -- even if the last sample or placeholder fails.
   INSERT INTO public.samples(project_id,organization_id,sample_id,field_id,matrix,location,depth,collection_date,
     collection_time,sample_type,preservation_type,container_type,sample_condition,container_count,created_by)
   VALUES(_project_id,lab,btrim(sample_row.sample_id),btrim(sample_row.field_id),sample_row.matrix,sample_row.location,
     sample_row.depth,sample_row.collection_date,sample_row.collection_time,coalesce(sample_row.sample_type,'grab'),
     sample_row.preservation_type,sample_row.container_type,sample_row.sample_condition,coalesce(sample_row.container_count,1),actor)
   RETURNING id INTO new_id;
   SELECT status INTO status_now FROM public.projects WHERE id=_project_id AND organization_id=lab;
   IF status_now IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Project is no longer active' USING ERRCODE='PT409'; END IF;
   IF EXISTS (SELECT 1 FROM public.samples s WHERE s.project_id=_project_id AND s.organization_id=lab
       AND s.sample_id=btrim(sample_row.sample_id) AND s.id<>new_id AND NOT(s.id=ANY(created_ids))) THEN
     RAISE EXCEPTION 'Sample ID already registered; refresh and retry' USING ERRCODE='PT409';
   END IF;
   SELECT array_agg(value::uuid ORDER BY value::uuid) INTO expected_ids
     FROM jsonb_array_elements_text(selected_matrix_ids->(sample_row.matrix::text));
   IF coalesce(cardinality(expected_ids),0)=0 THEN
     RAISE EXCEPTION 'Every sample needs configured tests' USING ERRCODE='23514';
   END IF;
   WITH inserted AS (
     INSERT INTO public.results(sample_id,parameter_config_id,organization_id,entered_by,status)
     SELECT new_id,c.id,lab,actor,'draft' FROM public.parameter_configs c
      WHERE c.organization_id=lab AND c.id=ANY(expected_ids) AND c.matrix=sample_row.matrix
     RETURNING parameter_config_id
   ) SELECT array_agg(parameter_config_id ORDER BY parameter_config_id) INTO assigned_ids FROM inserted;
   IF assigned_ids IS DISTINCT FROM expected_ids THEN
     RAISE EXCEPTION 'Test configuration changed; refresh and retry' USING ERRCODE='PT409';
   END IF;
   result_count:=cardinality(assigned_ids);
   total_results:=total_results+result_count;
   IF total_results>10000 THEN
     RAISE EXCEPTION 'Split oversized registration batches' USING ERRCODE='23514';
   END IF;
   created_ids:=array_append(created_ids,new_id);
 END LOOP;
 RETURN cardinality(created_ids);
END;
$$;

-- Last definition: 20261213090000_qc_explicit_pairing.sql
CREATE OR REPLACE FUNCTION public.set_qc_parent_sample(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_parent_id uuid,_reason text
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $pair$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); child public.samples%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'QC pairing requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory registration role required' USING ERRCODE='42501';
 END IF;
 IF nullif(btrim(_reason),'') IS NULL OR length(btrim(_reason))>1000 THEN
   RAISE EXCEPTION 'A QC pairing reason is required' USING ERRCODE='22023';
 END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=child.project_id AND p.organization_id=lab
   AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Active unreleased laboratory project required' USING ERRCODE='42501'; END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample unavailable' USING ERRCODE='42501'; END IF;
 IF child.sample_type NOT IN ('DUP','MS') OR child.status='released' THEN
   RAISE EXCEPTION 'Only an unreleased duplicate or matrix spike may be paired' USING ERRCODE='23514';
 END IF;
 IF child.qc_parent_sample_id IS DISTINCT FROM _expected_parent THEN
   RAISE EXCEPTION 'QC relationship changed; refresh and retry' USING ERRCODE='PT409';
 END IF;
 IF _parent_id IS NOT DISTINCT FROM _expected_parent THEN
   RAISE EXCEPTION 'Select a different QC parent' USING ERRCODE='22023';
 END IF;
 IF _parent_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.samples s
   WHERE s.id=_parent_id AND s.organization_id=lab AND s.project_id=child.project_id
     AND s.matrix=child.matrix AND s.sample_type IN ('grab','composite') AND s.id<>child.id AND s.status<>'released') THEN
   RAISE EXCEPTION 'Select an ordinary sample from the same laboratory, project and matrix' USING ERRCODE='23514';
 END IF;
 UPDATE public.samples SET qc_parent_sample_id=_parent_id,qc_pair_reason=btrim(_reason),
   qc_paired_by=actor,qc_paired_at=clock_timestamp()
 WHERE id=child.id AND organization_id=lab AND qc_parent_sample_id IS NOT DISTINCT FROM _expected_parent;
 IF NOT FOUND THEN RAISE EXCEPTION 'QC relationship changed; refresh and retry' USING ERRCODE='PT409'; END IF;
END;
$pair$;

-- Last definition: 20261213220500_bind_qc_pair_revision.sql
CREATE OR REPLACE FUNCTION public.set_qc_parent_sample_at_revision(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,
 _expected_paired_at timestamptz,_parent_id uuid,_reason text
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $pair$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); project uuid; current_pair public.samples%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'QC pairing requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory registration role required' USING ERRCODE='42501';
 END IF;
 SELECT s.project_id INTO project FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample unavailable' USING ERRCODE='42501'; END IF;
 -- Same parent-project lock order as the established pair operation.
 PERFORM 1 FROM public.projects p WHERE p.id=project AND p.organization_id=lab
   AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Active unreleased laboratory project required' USING ERRCODE='42501'; END IF;
 SELECT s.* INTO current_pair FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab AND s.project_id=project;
 IF NOT FOUND OR current_pair.qc_parent_sample_id IS DISTINCT FROM _expected_parent
   OR current_pair.qc_paired_at IS DISTINCT FROM _expected_paired_at THEN
   RAISE EXCEPTION 'QC relationship revision changed; refresh and retry' USING ERRCODE='PT409';
 END IF;
 PERFORM public.set_qc_parent_sample(_expected_actor,_expected_lab,_sample_id,_expected_parent,_parent_id,_reason);
END;
$pair$;

-- Last definition: 20261213220500_bind_qc_pair_revision.sql
CREATE OR REPLACE FUNCTION public.get_duplicate_qc_comparison_at_pair(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_expected_paired_at timestamptz
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,
 native_value numeric,duplicate_value numeric,rpd_percent numeric,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $compare$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 -- Stable invoker functions use the same statement snapshot for this check and RPD.
 IF NOT EXISTS (SELECT 1 FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab
   AND s.sample_type='DUP' AND s.qc_parent_sample_id IS NOT DISTINCT FROM _expected_parent
   AND s.qc_paired_at IS NOT DISTINCT FROM _expected_paired_at) THEN
   RAISE EXCEPTION 'QC relationship revision changed; refresh and retry' USING ERRCODE='PT409';
 END IF;
 RETURN QUERY SELECT * FROM public.get_duplicate_qc_comparison(_expected_actor,_expected_lab,_sample_id);
END;
$compare$;

-- Last definition: 20261214010000_spike_qc_advisory.sql
CREATE OR REPLACE FUNCTION public.get_matrix_spike_qc_evidence(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_expected_paired_at timestamptz
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,native_value numeric,spike_value numeric,batch_id text,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $spike$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); child public.samples%ROWTYPE; native public.samples%ROWTYPE;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab
   AND s.sample_type='MS' AND s.qc_parent_sample_id IS NOT DISTINCT FROM _expected_parent
   AND s.qc_paired_at IS NOT DISTINCT FROM _expected_paired_at;
 IF NOT FOUND THEN RAISE EXCEPTION 'Matrix spike relationship revision changed; refresh and retry' USING ERRCODE='PT409'; END IF;
 SELECT s.* INTO native FROM public.samples s WHERE s.id=child.qc_parent_sample_id AND s.organization_id=lab
   AND s.project_id=child.project_id AND s.matrix=child.matrix AND s.sample_type IN ('grab','composite');
 IF NOT FOUND THEN RAISE EXCEPTION 'An explicit comparable native sample is required' USING ERRCODE='23514'; END IF;
 RETURN QUERY
 WITH readings AS (
   SELECT r.sample_id,r.parameter_config_id AS cfg,r.batch_id AS batch,r.status,r.approved_at,
     a.metadata AS meta,a.analytical_value AS val,
     count(*) OVER (PARTITION BY r.sample_id,r.parameter_config_id) AS n
   FROM public.results r LEFT JOIN public.result_approval_snapshots a
     ON a.result_id=r.id AND a.organization_id=lab AND a.sample_id=r.sample_id
     AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.organization_id=lab AND r.sample_id IN (child.id,native.id)
 ), evidence AS (
   SELECT r.*, CASE WHEN r.status='approved' AND r.approved_at IS NOT NULL
      AND r.val->'is_calculated'='false'::jsonb AND r.val->'is_below_mdl'='false'::jsonb
      AND r.val->'qualifier'='null'::jsonb AND jsonb_typeof(r.val->'canonical_value')='number'
      AND jsonb_typeof(r.meta->'mdl')='number' AND jsonb_typeof(r.meta->'loq')='number'
      AND r.meta->>'matrix'=child.matrix::text AND r.meta->>'parameter_config_id'=r.cfg::text
      AND r.val->>'canonical_unit'=r.meta->>'canonical_unit'
      AND r.val->>'entered_unit'=r.meta->>'canonical_unit'
      AND (r.meta->>'canonical_unit') IN ('mg/L','µg/L','ug/L','mg/L as N','µg/L as N','ug/L as N')
      AND (r.val->>'entered_value') ~ '^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$'
      AND left(upper(btrim(coalesce(r.meta->>'method_code',''))),5)<>'CALC_'
     THEN CASE WHEN (r.meta->>'mdl')::numeric>=0 AND (r.meta->>'loq')::numeric>=(r.meta->>'mdl')::numeric
      AND (r.val->>'canonical_value')::numeric>=greatest((r.meta->>'mdl')::numeric,(r.meta->>'loq')::numeric,0)
      AND (r.val->>'canonical_value')::numeric<=9007199254740991
      AND (r.val->>'canonical_value')::numeric=(r.val->>'entered_value')::numeric
      THEN (r.val->>'canonical_value')::numeric END END AS measured
   FROM readings r WHERE r.n=1
 ), cfgs AS (SELECT DISTINCT r.cfg FROM readings r), pairs AS (
   SELECT k.cfg,coalesce(s.meta->>'parameter_name',n.meta->>'parameter_name',k.cfg::text) AS label,
     n.val->>'canonical_unit' AS basis,n.measured AS nv,s.measured AS sv,n.batch::text AS batch,
     CASE WHEN n.measured IS NULL OR s.measured IS NULL THEN 'Missing, ambiguous, censored or unsupported approved concentration'
       WHEN nullif(btrim(n.batch::text),'') IS NULL OR nullif(btrim(s.batch::text),'') IS NULL OR n.batch<>s.batch THEN 'Matching analytical batch not recorded'
       WHEN n.meta IS DISTINCT FROM s.meta OR n.val->>'canonical_unit' IS DISTINCT FROM s.val->>'canonical_unit' THEN 'Approval-time analytical configuration differs'
       ELSE 'Comparable quantified evidence; added concentration required' END AS note
   FROM cfgs k LEFT JOIN evidence n ON n.sample_id=native.id AND n.cfg=k.cfg
   LEFT JOIN evidence s ON s.sample_id=child.id AND s.cfg=k.cfg
 )
 SELECT p.cfg,p.label,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.basis END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.nv END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.sv END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.batch END,p.note
 FROM pairs p ORDER BY p.label,p.cfg;
END;
$spike$;

-- Last definition: 20261214070500_bind_scientific_rule_revision.sql
CREATE OR REPLACE FUNCTION public.update_calculation_rule_for_actor(
 _expected_actor uuid,_expected_lab uuid,_id uuid,_expected_updated_at timestamptz,
 _expected_enabled boolean,_expected_overrides jsonb,_enabled boolean,_overrides jsonb
) RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $rule$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); changed integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
 OR lab IS DISTINCT FROM _expected_lab OR NOT public.is_admin(actor) THEN
  RAISE EXCEPTION 'Laboratory administrator identity changed' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL OR _expected_enabled IS NULL OR _enabled IS NULL
 OR jsonb_typeof(_expected_overrides) IS DISTINCT FROM 'object'
 OR jsonb_typeof(_overrides) IS DISTINCT FROM 'object'
 OR EXISTS (SELECT 1 FROM jsonb_each(_overrides) AS v WHERE jsonb_typeof(v.value) <> 'number') THEN
  RAISE EXCEPTION 'Invalid calculation settings' USING ERRCODE='22023';
 END IF;
 -- Keep calculation settings within the explicit engineering bounds used by
 -- the configuration UI; no new laboratory SOP or threshold is inferred.
 IF _overrides IS DISTINCT FROM _expected_overrides THEN
  IF EXISTS (SELECT 1 FROM jsonb_each_text(_overrides) AS v
   WHERE (v.key IN ('persist_authorized','freshwater_method_approved',
       'ec25_confirmed_freshwater','ec25_confirmed_brackish','ec25_confirmed_seawater')
      AND v.value::numeric NOT IN (0,1))
    OR (v.key='carbonate_max_ph' AND v.value::numeric NOT BETWEEN 8.3 AND 10)
    OR (v.key ~ '^ec_(factor|min|max)_(freshwater|brackish|seawater)$' AND v.value::numeric<0)
    OR (v.key ~ '^ec_tolerance_(freshwater|brackish|seawater)$' AND
       (v.value::numeric<0 OR v.value::numeric>=1)))
   OR EXISTS (SELECT 1 FROM unnest(ARRAY['freshwater','brackish','seawater']) AS water(kind)
     WHERE COALESCE((_overrides->>('ec_factor_'||water.kind))::numeric,0)>0
       AND COALESCE((_overrides->>('ec_max_'||water.kind))::numeric,0)
           <=COALESCE((_overrides->>('ec_min_'||water.kind))::numeric,0)) THEN
   RAISE EXCEPTION 'Invalid calculation setting range' USING ERRCODE='22023';
  END IF;
 END IF;
 UPDATE public.calculation_rule_configs SET enabled=_enabled,overrides=_overrides
 WHERE id=_id AND organization_id=lab AND updated_at=_expected_updated_at
 AND enabled=_expected_enabled AND overrides=_expected_overrides;
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed<>1 THEN RAISE EXCEPTION 'Calculation rule changed or unavailable' USING ERRCODE='PT409'; END IF;
 RETURN true;
END;
$rule$;

-- Last definition: 20261214091500_bind_validation_rule_revision.sql
CREATE OR REPLACE FUNCTION public.update_validation_rule_for_actor(
 _expected_actor uuid,_expected_lab uuid,_id uuid,_expected_updated_at timestamptz,
 _expected_enabled boolean,_expected_thresholds jsonb,_enabled boolean,_thresholds jsonb
) RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $rule$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); changed integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
 OR lab IS DISTINCT FROM _expected_lab OR NOT public.is_admin(actor) THEN
  RAISE EXCEPTION 'Laboratory administrator identity changed' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL OR _expected_enabled IS NULL OR _enabled IS NULL
 OR jsonb_typeof(_expected_thresholds) IS DISTINCT FROM 'object'
 OR jsonb_typeof(_thresholds) IS DISTINCT FROM 'object' THEN
  RAISE EXCEPTION 'Invalid validation settings' USING ERRCODE='22023';
 END IF;
 IF _thresholds IS DISTINCT FROM _expected_thresholds THEN
  IF EXISTS (SELECT 1 FROM jsonb_each(_thresholds) AS v WHERE jsonb_typeof(v.value) <> 'number')
  OR EXISTS (SELECT 1 FROM jsonb_object_keys(_thresholds) AS k(key) WHERE NOT (_expected_thresholds ? k.key))
  OR EXISTS (SELECT 1 FROM jsonb_object_keys(_expected_thresholds) AS k(key) WHERE NOT (_thresholds ? k.key)) THEN
   RAISE EXCEPTION 'Invalid validation threshold fields' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each_text(_thresholds) AS v WHERE v.value::numeric < 0)
  OR (_thresholds->>'ratio_min')::numeric > (_thresholds->>'ratio_max')::numeric
  OR (_thresholds->>'typical_ratio_min')::numeric > (_thresholds->>'typical_ratio_max')::numeric
  OR (_thresholds->>'warning_threshold_percent')::numeric > (_thresholds->>'error_threshold_percent')::numeric THEN
   RAISE EXCEPTION 'Invalid validation threshold range' USING ERRCODE='22023';
  END IF;
 END IF;
 UPDATE public.validation_rule_configs SET enabled=_enabled,
 thresholds=CASE WHEN _thresholds IS DISTINCT FROM _expected_thresholds THEN _thresholds ELSE thresholds END
 WHERE id=_id AND organization_id=lab AND updated_at=_expected_updated_at
 AND enabled=_expected_enabled AND COALESCE(thresholds,'{}'::jsonb)=_expected_thresholds;
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed<>1 THEN RAISE EXCEPTION 'Validation rule changed or unavailable' USING ERRCODE='PT409'; END IF;
 RETURN true;
END;
$rule$;

-- Last definition: 20261215110000_result_feedback_history.sql
CREATE OR REPLACE FUNCTION public.result_feedback_history_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_result_id uuid,
 _expected_updated_at timestamptz,
 _before_created_at timestamptz DEFAULT NULL,_before_id uuid DEFAULT NULL
) RETURNS TABLE(
 id uuid,organization_id uuid,result_id uuid,result_updated_at timestamptz,
 created_at timestamptz,event_kind text,actor_id uuid,actor_name text,actor_source text,
 from_status text,to_status text,reason text,analyst_note text
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $feedback$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); current_revision timestamptz;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Feedback history access denied' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL OR (_before_created_at IS NULL) <> (_before_id IS NULL) THEN
   RAISE EXCEPTION 'Invalid feedback history revision or cursor' USING ERRCODE='22023';
 END IF;
 SELECT r.updated_at INTO current_revision
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
 WHERE r.id=_result_id AND r.organization_id=lab AND s.project_id=_project_id
   AND (public.is_admin(actor) OR public.has_role(actor,'qa_officer')
     OR public.result_department_role(r.parameter_config_id,true)
     OR (r.entered_by=actor AND public.result_department_role(r.parameter_config_id,false)));
 IF NOT FOUND THEN RAISE EXCEPTION 'Feedback history access denied' USING ERRCODE='42501'; END IF;
 IF current_revision IS DISTINCT FROM _expected_updated_at THEN
   RAISE EXCEPTION 'Result changed; reload feedback history' USING ERRCODE='PT409';
 END IF;
 RETURN QUERY
 SELECT a.id,a.organization_id,_result_id,current_revision,a.created_at::timestamptz,
   e.kind,a.user_id,nullif(btrim(p.full_name),''),a.actor_source::text,
   a.previous_value->>'status',a.new_value->>'status',
   CASE WHEN e.kind IN ('rejected','reopened') THEN
     CASE WHEN e.kind='reopened' THEN a.new_value->>'revision_reason' ELSE a.new_value->>'rejection_reason' END
   END,
   CASE WHEN e.kind IN ('note_saved','resubmitted') THEN a.new_value->>'analyst_notes' END
 FROM public.audit_logs a
 LEFT JOIN public.profiles p ON p.id=a.user_id AND p.organization_id=lab
 CROSS JOIN LATERAL (SELECT CASE
   WHEN a.new_value->>'status'='draft' AND a.previous_value->>'status' IN ('pending_review','reviewed')
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL THEN 'rejected'
   WHEN a.new_value->>'status'='draft' AND a.previous_value->>'status'='approved'
     AND nullif(btrim(a.new_value->>'revision_reason'),'') IS NOT NULL THEN 'reopened'
   WHEN a.previous_value->>'status'='draft' AND a.new_value->>'status'='pending_review'
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL THEN 'resubmitted'
   WHEN a.previous_value->>'status'='draft' AND a.new_value->>'status'='draft'
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL
     AND (a.previous_value->>'analyst_notes') IS DISTINCT FROM (a.new_value->>'analyst_notes') THEN 'note_saved'
 END AS kind) e
 WHERE a.organization_id=lab AND a.entity_type='results' AND a.entity_id=_result_id
   AND a.action='update' AND e.kind IS NOT NULL
   AND (_before_created_at IS NULL OR (a.created_at,a.id)<(_before_created_at,_before_id))
 ORDER BY a.created_at DESC,a.id DESC LIMIT 51;
END;
$feedback$;

-- Last definition: 20261215130000_department_analysis_start.sql
CREATE OR REPLACE FUNCTION public.start_department_analysis_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,_expected_sample_ids uuid[]
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $start$
DECLARE
 actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); snapshot jsonb;
 eligible uuid[]; expected uuid[]; started timestamptz; changed integer;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Commencement requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
 OR NOT EXISTS (SELECT 1 FROM public.departments d JOIN public.user_roles u ON u.organization_id=d.organization_id
   WHERE d.id=_department_id AND d.organization_id=lab AND d.is_active AND u.user_id=actor
     AND (u.role='admin' OR (u.role='lab_supervisor' AND u.department_id=d.id))) THEN
   RAISE EXCEPTION 'Authorized department supervisor or administrator required' USING ERRCODE='42501';
 END IF;
 IF _expected_sample_ids IS NULL OR cardinality(_expected_sample_ids) NOT BETWEEN 1 AND 10000
   OR array_ndims(_expected_sample_ids)<>1
   OR (SELECT count(DISTINCT x) FROM unnest(_expected_sample_ids) x)<>cardinality(_expected_sample_ids) THEN
   RAISE EXCEPTION 'Invalid commencement selection' USING ERRCODE='22023';
 END IF;
 SELECT array_agg(x ORDER BY x) INTO expected FROM unnest(_expected_sample_ids) x;
 -- Serialize with child writes and release; re-read the eligibility set after lock.
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab
   AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unreleased active project required' USING ERRCODE='42501'; END IF;
 snapshot:=public.department_analysis_for_actor(actor,lab,_project_id,_department_id);
 SELECT coalesce(array_agg((x->>'sample_id')::uuid ORDER BY (x->>'sample_id')::uuid),'{}'::uuid[])
   INTO eligible FROM jsonb_array_elements(snapshot->'samples') x WHERE x->>'state'='ready';
 IF eligible IS DISTINCT FROM expected THEN
   RAISE EXCEPTION 'Department commencement selection changed; refresh before starting' USING ERRCODE='PT409';
 END IF;
 started:=clock_timestamp();
 UPDATE public.samples s SET
   department_analysis_starts=s.department_analysis_starts||jsonb_build_object(_department_id::text,
     jsonb_build_object('started_at',started,'started_by',actor)),
   status=CASE WHEN s.status='received' THEN 'in_progress'::public.sample_status ELSE s.status END
 WHERE s.id=ANY(expected) AND s.organization_id=lab AND s.project_id=_project_id
   AND s.status IN ('received','in_progress') AND NOT (s.department_analysis_starts ? _department_id::text);
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed<>cardinality(expected) THEN
   RAISE EXCEPTION 'Commencement selection changed; no samples started' USING ERRCODE='PT409';
 END IF;
 RETURN public.department_analysis_for_actor(actor,lab,_project_id,_department_id);
END;
$start$;

-- Last definition: 20261215150000_recorded_validation_acknowledgement.sql
CREATE OR REPLACE FUNCTION public.acknowledge_recorded_validation_flag_for_actor(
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
   RAISE EXCEPTION 'Result changed; reload recorded flag' USING ERRCODE='PT409';
 END IF;
 UPDATE public.validation_errors v SET resolved=true,override_reason=normalized_reason,
   resolved_by=actor,resolved_at=clock_timestamp(),resolved_by_name=actor_name,resolved_result_updated_at=result_revision
 WHERE v.id=_flag_id AND v.organization_id=lab AND v.resolved IS NOT TRUE
   AND v.override_reason IS NULL AND v.resolved_by IS NULL AND v.resolved_at IS NULL
   AND v.resolved_by_name IS NULL AND v.resolved_result_updated_at IS NULL
 RETURNING v.id INTO changed;
 IF NOT FOUND THEN RAISE EXCEPTION 'Recorded flag already acknowledged or has legacy resolution evidence' USING ERRCODE='PT409'; END IF;
 RETURN changed;
END;
$ack$;

