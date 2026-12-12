-- #33: authoritative, explicitly enabled fixed-factor hardness calculations.
-- A calculation is not a measured entry. Store every calculation event and
-- reference it from the existing result, so normal review/report paths apply.
CREATE TABLE public.result_calculation_provenance (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  result_id uuid NOT NULL REFERENCES public.results(id) ON DELETE RESTRICT,
  organization_id uuid NOT NULL,
  sample_id uuid NOT NULL,
  rule_id text NOT NULL CHECK (rule_id IN ('CALC_TH','CALC_CA_H','CALC_MG_H')),
  formula_version text NOT NULL CHECK (formula_version='hardness-v1'),
  rule_config jsonb NOT NULL,
  target_metadata jsonb NOT NULL,
  input_snapshots jsonb NOT NULL CHECK (jsonb_typeof(input_snapshots)='array' AND jsonb_array_length(input_snapshots) BETWEEN 1 AND 2),
  output_value numeric NOT NULL CHECK (output_value>=0 AND output_value<=9007199254740991),
  output_unit text NOT NULL,
  calculated_by uuid NOT NULL,
  calculated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX result_calculation_lab_result_idx ON public.result_calculation_provenance(organization_id,result_id);
ALTER TABLE public.results ADD COLUMN calculation_provenance_id uuid REFERENCES public.result_calculation_provenance(id) ON DELETE RESTRICT;
ALTER TABLE public.result_calculation_provenance ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.result_calculation_provenance FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.result_calculation_provenance TO authenticated;
CREATE POLICY "Read own visible calculated result evidence" ON public.result_calculation_provenance
 FOR SELECT TO authenticated USING (organization_id=(SELECT public.get_my_org_id()) AND EXISTS (
 SELECT 1 FROM public.results r WHERE r.id=result_calculation_provenance.result_id
 AND r.organization_id=result_calculation_provenance.organization_id
 AND (r.entered_by=auth.uid() OR public.is_admin(auth.uid()) OR public.has_role(auth.uid(),'qa_officer')
      OR public.result_department_role(r.parameter_config_id,true))));

-- No application user can supply a calculated value or write provenance.
-- Check current source approval identity rather than updated_at (review
-- transitions change timestamps, but approved analytical evidence is fixed).
CREATE FUNCTION public.hardness_provenance_current(_result_id uuid,_provenance_id uuid,_check_config boolean)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 lab uuid:=public.get_my_org_id();
 proof public.result_calculation_provenance%ROWTYPE;
 output_row public.results%ROWTYPE;
 inp jsonb;
BEGIN
 IF auth.uid() IS NULL OR lab IS NULL OR _provenance_id IS NULL THEN RETURN false; END IF;
 SELECT * INTO proof FROM public.result_calculation_provenance
  WHERE id=_provenance_id AND result_id=_result_id AND organization_id=lab;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT * INTO output_row FROM public.results WHERE id=_result_id AND organization_id=lab;
 IF NOT FOUND OR output_row.sample_id IS DISTINCT FROM proof.sample_id THEN RETURN false; END IF;
 -- Do not expose even existence to unrelated department users.
 IF current_user NOT IN ('postgres','supabase_admin') THEN RETURN false; END IF;
 IF NOT (output_row.entered_by=auth.uid() OR public.is_admin(auth.uid())
    OR public.has_role(auth.uid(),'qa_officer') OR public.result_department_role(output_row.parameter_config_id,true)
    OR public.result_department_role(output_row.parameter_config_id,false)
    OR public.has_role(auth.uid(),'lab_supervisor')) THEN RETURN false; END IF;
 FOR inp IN SELECT value FROM jsonb_array_elements(proof.input_snapshots) LOOP
  IF NOT EXISTS (SELECT 1 FROM public.results r JOIN public.result_approval_snapshots s
   ON s.result_id=r.id AND s.approved_at=r.approved_at AND s.approved_by=r.approved_by
   AND s.organization_id=r.organization_id AND s.sample_id=r.sample_id
   WHERE r.id=(inp->>'result_id')::uuid AND r.organization_id=lab AND r.sample_id=proof.sample_id
    AND r.status='approved' AND r.is_calculated IS NOT TRUE
    AND r.approved_at=(inp->>'approved_at')::timestamptz
    AND r.approved_by=(inp->>'approved_by')::uuid
    AND s.metadata=inp->'metadata' AND s.analytical_value=inp->'analytical_value') THEN RETURN false; END IF;
 END LOOP;
 IF _check_config THEN
  -- Before re-review/approval, ensure rule and target catalogue remain in
  -- force. Lock those rows so concurrent configuration changes cannot race.
  PERFORM 1 FROM public.calculation_rule_configs c WHERE c.id=(proof.rule_config->>'id')::uuid
   AND c.organization_id=lab AND to_jsonb(c)=proof.rule_config AND c.enabled FOR SHARE;
  IF NOT FOUND THEN RETURN false; END IF;
  PERFORM 1 FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
   JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
   WHERE c.id=output_row.parameter_config_id AND c.organization_id=lab
   AND jsonb_build_object('config',to_jsonb(c),'parameter',to_jsonb(p),'method',to_jsonb(m))=proof.target_metadata
   FOR SHARE OF c,p,m;
  IF NOT FOUND THEN RETURN false; END IF;
 END IF;
 RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION public.hardness_provenance_current(uuid,uuid,boolean) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.hardness_provenance_current(uuid,uuid,boolean) TO authenticated;

CREATE FUNCTION public.persist_hardness_result(_project_id uuid,_result_id uuid,_expected_updated_at timestamptz)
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
 output_aliases text[]; src_aliases text[]; opposite_aliases text[]; allowed_units text[]; val jsonb; meta jsonb;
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
   RAISE EXCEPTION 'Target changed, is not an editable calculation draft, or contains measured data' USING ERRCODE='40001';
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
  ELSE RAISE EXCEPTION 'Method is not an authorized fixed hardness calculation' USING ERRCODE='23514';
 END CASE;
 IF cfg.matrix IS DISTINCT FROM sample_row.matrix OR param.result_type<>'numeric'
  OR NOT (lower(btrim(param.abbreviation))=ANY(output_aliases) OR lower(btrim(param.name))=ANY(output_aliases))
  OR cfg.canonical_unit NOT IN ('mg/L as CaCO₃','mg/L as CaCO3') OR cfg.decimal_places<>1 THEN
  RAISE EXCEPTION 'Calculation target must have matching matrix, analyte, unit and one decimal place' USING ERRCODE='23514';
 END IF;
 IF (SELECT count(*) FROM public.calculation_rule_configs WHERE organization_id=lab AND rule_id=meth.code)<>1 THEN
  RAISE EXCEPTION 'Missing or ambiguous hardness rule configuration' USING ERRCODE='23514';
 END IF;
 SELECT * INTO rule FROM public.calculation_rule_configs WHERE organization_id=lab AND rule_id=meth.code FOR SHARE;
 IF NOT FOUND OR NOT rule.enabled OR rule.overrides->'persist_authorized' IS DISTINCT FROM '1'::jsonb THEN
  RAISE EXCEPTION 'Laboratory has not explicitly authorized persistence for this rule' USING ERRCODE='23514';
 END IF;
 FOREACH element IN ARRAY required_elements LOOP
  src_aliases:=CASE WHEN element='Ca' THEN ARRAY['ca','calcium','ca2+'] ELSE ARRAY['mg','magnesium','mg2+'] END;
  opposite_aliases:=CASE WHEN element='Ca' THEN ARRAY['mg','magnesium','mg2+'] ELSE ARRAY['ca','calcium','ca2+'] END;
  allowed_units:=CASE WHEN element='Ca' THEN ARRAY['mg/L','mg/L as Ca'] ELSE ARRAY['mg/L','mg/L as Mg'] END;
  -- Select across the full sample, not an analyst's filtered UI. Ambiguous
  -- methods or duplicate candidates are deliberately withheld.
  SELECT array_agg(r.id ORDER BY r.id) INTO input_ids FROM public.results r
   JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=lab AND c.matrix=sample_row.matrix
   JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
   WHERE r.sample_id=target.sample_id AND r.organization_id=lab AND r.is_calculated IS NOT TRUE AND r.id<>target.id
    AND (lower(btrim(p.abbreviation))=ANY(src_aliases) OR lower(btrim(p.name))=ANY(src_aliases));
  IF coalesce(cardinality(input_ids),0)<>1 THEN RAISE EXCEPTION 'Missing or ambiguous measured hardness input' USING ERRCODE='23514'; END IF;
  SELECT * INTO STRICT src FROM public.results WHERE id=input_ids[1] AND organization_id=lab FOR SHARE;
  IF src.status<>'approved' OR src.entered_by IS DISTINCT FROM actor OR NOT public.result_department_role(src.parameter_config_id,false) THEN
   RAISE EXCEPTION 'Hardness inputs require the same assigned analyst and independent approval' USING ERRCODE='23514';
  END IF;
  SELECT * INTO STRICT src_cfg FROM public.parameter_configs WHERE id=src.parameter_config_id AND organization_id=lab FOR SHARE;
  SELECT * INTO STRICT src_param FROM public.parameters WHERE id=src_cfg.parameter_id AND organization_id=lab FOR SHARE;
  IF src_param.department_id IS DISTINCT FROM param.department_id
   OR (param.department_id IS NULL AND src_param.lab_section IS DISTINCT FROM param.lab_section)
   OR src_param.result_type<>'numeric'
   OR lower(btrim(src_param.abbreviation))=ANY(opposite_aliases) OR lower(btrim(src_param.name))=ANY(opposite_aliases)
   OR source_snapshots @> jsonb_build_array(jsonb_build_object('result_id',src.id)) THEN
   RAISE EXCEPTION 'Hardness inputs must be distinct, unambiguous numeric results in the same department' USING ERRCODE='23514';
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
   RAISE EXCEPTION 'Hardness input is not a quantified matching concentration' USING ERRCODE='23514';
  END IF;
  calculated:=calculated+concentration*CASE WHEN element='Ca' THEN 2.497 ELSE 4.118 END;
  source_snapshots:=source_snapshots||jsonb_build_array(jsonb_build_object('element',element,'result_id',src.id,
   'approved_at',snap.approved_at,'approved_by',snap.approved_by,'metadata',meta,'analytical_value',val));
 END LOOP;
 calculated:=round(calculated,1);
 IF calculated>9007199254740991 OR cfg.mdl<0 OR cfg.loq<cfg.mdl OR calculated<greatest(cfg.mdl,cfg.loq)
    OR (cfg.min_value IS NOT NULL AND calculated<cfg.min_value) OR (cfg.max_value IS NOT NULL AND calculated>cfg.max_value) THEN
  RAISE EXCEPTION 'Calculated value is outside authorized target reporting limits' USING ERRCODE='23514';
 END IF;
 INSERT INTO public.result_calculation_provenance(result_id,organization_id,sample_id,rule_id,formula_version,
  rule_config,target_metadata,input_snapshots,output_value,output_unit,calculated_by)
 VALUES(target.id,lab,target.sample_id,meth.code,'hardness-v1',to_jsonb(rule),
  jsonb_build_object('config',to_jsonb(cfg),'parameter',to_jsonb(param),'method',to_jsonb(meth)),
  source_snapshots,calculated,cfg.canonical_unit,actor) RETURNING id INTO proof_id;
 UPDATE public.results SET is_calculated=true,calculation_provenance_id=proof_id,
  entered_value=calculated::text,canonical_value=calculated,entered_unit=cfg.canonical_unit,canonical_unit=cfg.canonical_unit,
  qualifier=NULL,is_below_mdl=false,entered_by=actor,entered_at=clock_timestamp(),updated_at=clock_timestamp()
  WHERE id=target.id AND organization_id=lab;
 RETURN calculated;
END;
$$;
REVOKE ALL ON FUNCTION public.persist_hardness_result(uuid,uuid,timestamptz) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.persist_hardness_result(uuid,uuid,timestamptz) TO authenticated;

CREATE OR REPLACE FUNCTION public.guard_result_workflow()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp
AS $$
DECLARE
 actor uuid := auth.uid();
 lab uuid := public.get_my_org_id();
 row_sample uuid;
 row_config uuid;
 row_org uuid;
 open_project boolean;
 has_value boolean;
BEGIN
 -- Privileged offline seed/migration sessions only; service-role API writes
 -- without an accountable user are not an alternate workflow.
 IF current_user IN ('postgres','supabase_admin') AND actor IS NULL THEN
   IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
 END IF;
 IF actor IS NULL OR lab IS NULL THEN RAISE EXCEPTION 'Result workflow requires a laboratory user' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN
   row_sample:=OLD.sample_id; row_config:=OLD.parameter_config_id; row_org:=OLD.organization_id;
 ELSE
   row_sample:=NEW.sample_id; row_config:=NEW.parameter_config_id; row_org:=NEW.organization_id;
 END IF;
 SELECT EXISTS (
   SELECT 1 FROM public.samples s JOIN public.projects p ON p.id=s.project_id AND p.organization_id=s.organization_id
   JOIN public.parameter_configs c ON c.id=row_config AND c.organization_id=s.organization_id
   JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=c.organization_id
   WHERE s.id=row_sample AND s.organization_id=lab AND s.status<>'released'
     AND p.results_issued_date IS NULL
 ) INTO open_project;
 IF row_org IS DISTINCT FROM lab OR NOT open_project THEN
   RAISE EXCEPTION 'Result references must belong to an unreleased laboratory project' USING ERRCODE='42501';
 END IF;
 IF TG_OP='DELETE' THEN
   IF OLD.status<>'draft' OR nullif(btrim(OLD.entered_value),'') IS NOT NULL OR OLD.canonical_value IS NOT NULL THEN
     RAISE EXCEPTION 'Only empty draft placeholders may be deleted' USING ERRCODE='42501';
   END IF;
   RETURN OLD;
 END IF;
 has_value:=nullif(btrim(NEW.entered_value),'') IS NOT NULL;
 IF TG_OP='INSERT' THEN
   IF NEW.status<>'draft' OR NEW.entered_by IS DISTINCT FROM actor
     OR NEW.reviewed_by IS NOT NULL OR NEW.reviewed_at IS NOT NULL OR NEW.review_notes IS NOT NULL
     OR NEW.approved_by IS NOT NULL OR NEW.approved_at IS NOT NULL OR NEW.approval_notes IS NOT NULL
     OR NEW.rejected_by IS NOT NULL OR NEW.rejected_at IS NOT NULL OR NEW.rejection_reason IS NOT NULL
     OR NEW.previous_value IS NOT NULL OR NEW.revision_reason IS NOT NULL OR coalesce(NEW.revision_number,0)<>0
     OR NEW.is_calculated IS TRUE OR NEW.calculation_provenance_id IS NOT NULL
     OR (has_value AND EXISTS (SELECT 1 FROM public.parameter_configs c JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
          WHERE c.id=row_config AND c.organization_id=lab AND m.code IN ('CALC_TH','CALC_CA_H','CALC_MG_H'))) THEN
     RAISE EXCEPTION 'New results must be unreviewed measured drafts' USING ERRCODE='42501';
   END IF;
   IF NOT public.result_department_role(row_config,false) AND NOT (
      NOT has_value AND NEW.canonical_value IS NULL AND
      (public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'))) THEN
     RAISE EXCEPTION 'Analyst department assignment required for result entry' USING ERRCODE='42501';
   END IF;
   NEW.entered_at:=CASE WHEN has_value THEN now() ELSE NULL END;
   RETURN NEW;
 END IF;
 -- The QA correction RPC is privileged but may make only this exact transition.
 IF current_user IN ('postgres','supabase_admin') AND OLD.status='approved'
   AND NEW.status='draft' AND OLD.organization_id=lab
   AND public.has_role(actor,'qa_officer') AND OLD.entered_by IS NOT NULL
   AND OLD.entered_by<>actor AND OLD.is_calculated IS NOT TRUE
   AND NEW.previous_value IS NOT DISTINCT FROM OLD.entered_value
   AND NEW.revision_number=coalesce(OLD.revision_number,0)+1
   AND nullif(btrim(NEW.revision_reason),'') IS NOT NULL
   AND length(NEW.revision_reason)<=2000
   AND NEW.rejection_reason=NEW.revision_reason
   AND NEW.rejected_by=actor AND NEW.rejected_at IS NOT NULL
   AND NEW.reviewed_by IS NULL AND NEW.reviewed_at IS NULL AND NEW.review_notes IS NULL
   AND NEW.approved_by IS NULL AND NEW.approved_at IS NULL AND NEW.approval_notes IS NULL
   AND (to_jsonb(NEW)-ARRAY['status','updated_at','previous_value','revision_number','revision_reason','rejection_reason','rejected_by','rejected_at','reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes'])
       IS NOT DISTINCT FROM
       (to_jsonb(OLD)-ARRAY['status','updated_at','previous_value','revision_number','revision_reason','rejection_reason','rejected_by','rejected_at','reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes']) THEN
   RETURN NEW;
 END IF;
 -- The calculated-result RPC may write exactly the value from an immutable
 -- server-created proof into an existing blank or calculated draft.
 IF current_user IN ('postgres','supabase_admin') AND OLD.status='draft' AND NEW.status='draft'
    AND NEW.is_calculated AND OLD.organization_id=lab AND NEW.entered_by=actor
    AND public.result_department_role(row_config,false)
    AND ((OLD.is_calculated AND OLD.entered_by=actor) OR (NOT OLD.is_calculated
      AND nullif(btrim(OLD.entered_value),'') IS NULL AND OLD.canonical_value IS NULL))
    AND NEW.qualifier IS NULL AND NEW.is_below_mdl IS FALSE
    AND EXISTS (SELECT 1 FROM public.result_calculation_provenance p
      WHERE p.id=NEW.calculation_provenance_id AND p.result_id=OLD.id AND p.organization_id=lab
      AND p.sample_id=OLD.sample_id AND p.calculated_by=actor
      AND p.output_value=NEW.canonical_value AND p.output_value::text=NEW.entered_value
      AND p.output_unit=NEW.canonical_unit AND p.output_unit=NEW.entered_unit)
    AND public.hardness_provenance_current(OLD.id,NEW.calculation_provenance_id,true)
    AND (to_jsonb(NEW)-ARRAY['is_calculated','calculation_provenance_id','entered_value','canonical_value','entered_unit','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','updated_at'])
      IS NOT DISTINCT FROM
      (to_jsonb(OLD)-ARRAY['is_calculated','calculation_provenance_id','entered_value','canonical_value','entered_unit','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','updated_at']) THEN
   RETURN NEW;
 END IF;
 -- A QA correction invalidates dependent computed rows atomically before
 -- reopening their measured input. Historical evidence stays in provenance
 -- and approval snapshots; the blank draft cannot enter review.
 IF current_user IN ('postgres','supabase_admin') AND public.has_role(actor,'qa_officer')
    AND OLD.organization_id=lab AND OLD.is_calculated AND OLD.calculation_provenance_id IS NOT NULL
    AND NEW.is_calculated AND NEW.status='draft' AND NEW.calculation_provenance_id IS NULL
    AND NEW.entered_value IS NULL AND NEW.canonical_value IS NULL AND NEW.entered_unit IS NULL AND NEW.canonical_unit IS NULL
    AND NEW.qualifier IS NULL AND NEW.is_below_mdl IS FALSE AND NEW.entered_at IS NULL
    AND NEW.reviewed_by IS NULL AND NEW.reviewed_at IS NULL AND NEW.review_notes IS NULL
    AND NEW.approved_by IS NULL AND NEW.approved_at IS NULL AND NEW.approval_notes IS NULL
    AND NEW.previous_value IS NOT DISTINCT FROM OLD.entered_value AND NEW.revision_number=coalesce(OLD.revision_number,0)+1
    AND NEW.revision_reason='Calculated result invalidated by measured-input correction'
    AND NEW.rejection_reason=NEW.revision_reason AND NEW.rejected_by=actor AND NEW.rejected_at IS NOT NULL
    AND (to_jsonb(NEW)-ARRAY['status','calculation_provenance_id','entered_value','canonical_value','entered_unit','canonical_unit','qualifier','is_below_mdl','entered_at','updated_at','previous_value','revision_number','revision_reason','rejection_reason','rejected_by','rejected_at','reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes'])
      IS NOT DISTINCT FROM
      (to_jsonb(OLD)-ARRAY['status','calculation_provenance_id','entered_value','canonical_value','entered_unit','canonical_unit','qualifier','is_below_mdl','entered_at','updated_at','previous_value','revision_number','revision_reason','rejection_reason','rejected_by','rejected_at','reviewed_by','reviewed_at','review_notes','approved_by','approved_at','approval_notes']) THEN
   RETURN NEW;
 END IF;
 IF OLD.status='approved' OR OLD.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Approved results require a controlled correction workflow' USING ERRCODE='42501';
 END IF;
 IF OLD.status='draft' AND NEW.status='draft' THEN
   IF OLD.is_calculated OR NEW.is_calculated OR NEW.calculation_provenance_id IS NOT NULL
      OR (has_value AND EXISTS (SELECT 1 FROM public.parameter_configs c JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
          WHERE c.id=row_config AND c.organization_id=lab AND m.code IN ('CALC_TH','CALC_CA_H','CALC_MG_H'))) THEN
      RAISE EXCEPTION 'Calculated values must be produced by the authorized calculation workflow' USING ERRCODE='42501';
   END IF;
   IF NOT public.result_department_role(OLD.parameter_config_id,false)
     OR (OLD.entered_by IS DISTINCT FROM actor AND
         (nullif(btrim(OLD.entered_value),'') IS NOT NULL OR OLD.canonical_value IS NOT NULL))
     OR NEW.entered_by IS DISTINCT FROM actor
     OR (to_jsonb(NEW)-ARRAY['entered_value','entered_unit','canonical_value','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','analyst_notes','analysis_date','instrument_id','batch_id','updated_at'])
        IS DISTINCT FROM
        (to_jsonb(OLD)-ARRAY['entered_value','entered_unit','canonical_value','canonical_unit','qualifier','is_below_mdl','entered_by','entered_at','analyst_notes','analysis_date','instrument_id','batch_id','updated_at']) THEN
     RAISE EXCEPTION 'Only assigned analysts may edit their draft values or claim an empty placeholder' USING ERRCODE='42501';
   END IF;
   NEW.entered_at:=CASE WHEN has_value THEN now() ELSE NULL END;
   RETURN NEW;
 END IF;
 -- On a transition, permit only the current UI's status/actor/time/reason
 -- fields. All analytical inputs, keys, ownership and prior provenance freeze.
 IF (to_jsonb(NEW)-ARRAY['status','updated_at','reviewed_by','reviewed_at','approved_by','approved_at','rejected_by','rejected_at','rejection_reason'])
    IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['status','updated_at','reviewed_by','reviewed_at','approved_by','approved_at','rejected_by','rejected_at','rejection_reason']) THEN
   RAISE EXCEPTION 'Cannot change analytical data during a workflow transition' USING ERRCODE='42501';
 END IF;
 IF NEW.status IN ('pending_review','reviewed','approved') AND OLD.is_calculated
   AND (NOT public.hardness_provenance_current(OLD.id,OLD.calculation_provenance_id,true)
     OR NOT EXISTS (SELECT 1 FROM public.result_calculation_provenance p WHERE p.id=OLD.calculation_provenance_id
        AND p.result_id=OLD.id AND p.organization_id=lab AND p.sample_id=OLD.sample_id
        AND p.output_value=OLD.canonical_value AND p.output_value::text=OLD.entered_value
        AND p.output_unit=OLD.canonical_unit AND p.output_unit=OLD.entered_unit)) THEN
   RAISE EXCEPTION 'Calculated evidence is missing or stale; recalculate before review' USING ERRCODE='23514';
 END IF;
 -- Discard all caller-supplied approval actors and timestamps.
 NEW.reviewed_by:=OLD.reviewed_by; NEW.reviewed_at:=OLD.reviewed_at;
 NEW.approved_by:=OLD.approved_by; NEW.approved_at:=OLD.approved_at;
 NEW.rejected_by:=OLD.rejected_by; NEW.rejected_at:=OLD.rejected_at;
 IF NEW.status<>'draft' THEN NEW.rejection_reason:=OLD.rejection_reason; END IF;
 IF OLD.status='draft' AND NEW.status='pending_review'
    AND OLD.entered_by=actor AND public.result_department_role(row_config,false) AND has_value THEN
   NEW.reviewed_by:=NULL; NEW.reviewed_at:=NULL; NEW.approved_by:=NULL; NEW.approved_at:=NULL;
 ELSIF OLD.status='pending_review' AND NEW.status='reviewed'
    AND public.result_department_role(row_config,true) AND has_value
    AND OLD.entered_by IS NOT NULL AND OLD.entered_by<>actor THEN
   NEW.reviewed_by:=actor; NEW.reviewed_at:=now();
 ELSIF OLD.status='reviewed' AND NEW.status='approved'
    AND public.has_role(actor,'qa_officer') AND has_value
    AND OLD.entered_by IS NOT NULL AND OLD.reviewed_by IS NOT NULL AND OLD.reviewed_at IS NOT NULL
    AND OLD.entered_by<>actor AND OLD.reviewed_by<>actor AND OLD.reviewed_by<>OLD.entered_by THEN
   NEW.approved_by:=actor; NEW.approved_at:=clock_timestamp();
 ELSIF NEW.status='draft' AND (
    (OLD.status='pending_review' AND public.result_department_role(row_config,true))
    OR (OLD.status='reviewed' AND public.has_role(actor,'qa_officer')))
    AND OLD.entered_by IS NOT NULL AND OLD.entered_by<>actor
    AND nullif(btrim(NEW.rejection_reason),'') IS NOT NULL THEN
   NEW.rejected_by:=actor; NEW.rejected_at:=now();
   NEW.reviewed_by:=NULL; NEW.reviewed_at:=NULL; NEW.approved_by:=NULL; NEW.approved_at:=NULL;
 ELSE
   RAISE EXCEPTION 'Invalid result transition, missing value, or separation of duties violation' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END;
$$;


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
  IF sample_row.status='released' OR target.is_calculated IS TRUE OR target.entered_by IS NULL
     OR target.entered_by=actor THEN
    RAISE EXCEPTION 'Result is not eligible for pre-release correction' USING ERRCODE='42501';
  END IF;
  IF target.status<>'approved' OR target.updated_at IS DISTINCT FROM _expected_updated_at
     OR target.approved_at IS DISTINCT FROM _expected_approved_at THEN
    RAISE EXCEPTION 'Approval changed; refresh before correction' USING ERRCODE='40001';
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
             OR (r.is_calculated AND (NOT public.hardness_provenance_current(r.id,r.calculation_provenance_id,false)
               OR NOT EXISTS (SELECT 1 FROM public.result_calculation_provenance cp WHERE cp.id=r.calculation_provenance_id
                 AND cp.result_id=r.id AND cp.organization_id=lab AND cp.sample_id=r.sample_id
                 AND cp.output_value=r.canonical_value AND cp.output_value::text=r.entered_value
                 AND cp.output_unit=r.canonical_unit AND cp.output_unit=r.entered_unit)))
             OR r.entered_by IS NULL OR r.reviewed_by IS NULL OR r.reviewed_at IS NULL
             OR r.approved_by IS NULL OR r.approved_at IS NULL
             OR r.entered_by=r.reviewed_by OR r.entered_by=r.approved_by OR r.reviewed_by=r.approved_by
             OR NOT EXISTS (
               SELECT 1 FROM public.parameter_configs c WHERE c.id=r.parameter_config_id AND c.organization_id=lab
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

CREATE OR REPLACE FUNCTION public.capture_result_approval_snapshot()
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
      'is_calculated', NEW.is_calculated, 'calculation_provenance_id', NEW.calculation_provenance_id, 'entered_by', NEW.entered_by,
      'entered_at', NEW.entered_at, 'reviewed_by', NEW.reviewed_by,
      'reviewed_at', NEW.reviewed_at, 'revision_number', NEW.revision_number
    ));
  RETURN NEW;
END;
$$;
