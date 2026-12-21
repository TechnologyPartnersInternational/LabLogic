-- #19 CALC-14: exact calculated values; configurable display/report precision.
-- Existing measured storage contract stays at six fractional digits and the
-- existing magnitude limit. Seven authorized formulas need at most nine
-- fractional digits (six-decimal inputs multiplied by three-decimal factors).
-- Drop the coercing typmod, not the value bounds: do not rewrite or re-round
-- historical approvals, proof rows or issued certificates.
-- PostgreSQL tracks column-type dependencies in RLS policy expressions.
-- Preserve every dependent policy exactly, including role set, command,
-- permissiveness, expressions and comment. All DDL is in one atomic DO
-- statement under an exclusive table lock; RLS is never disabled.
DO $precision$
DECLARE
 policies jsonb; item jsonb; current_policy record; role_list text;
 target_table constant regclass := 'public.results'::regclass;
 target_attnum smallint;
BEGIN
 LOCK TABLE public.results IN ACCESS EXCLUSIVE MODE;
 SELECT attnum INTO STRICT target_attnum FROM pg_catalog.pg_attribute
  WHERE attrelid=target_table AND attname='canonical_value' AND NOT attisdropped;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.schema_name,x.table_name,x.policy_name),'[]'::jsonb)
 INTO policies
 FROM (
  SELECT p.polrelid AS relation_id, n.nspname AS schema_name, c.relname AS table_name,
   p.polname AS policy_name, p.polpermissive AS permissive, p.polcmd::text AS command,
   p.polroles AS role_ids, pg_catalog.pg_get_expr(p.polqual,p.polrelid) AS using_expression,
   pg_catalog.pg_get_expr(p.polwithcheck,p.polrelid) AS check_expression,
   pg_catalog.obj_description(p.oid,'pg_policy') AS policy_comment
  FROM pg_catalog.pg_policy p
  JOIN pg_catalog.pg_class c ON c.oid=p.polrelid
  JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
  WHERE EXISTS (SELECT 1 FROM pg_catalog.pg_depend d
   WHERE d.classid='pg_catalog.pg_policy'::regclass AND d.objid=p.oid
     AND d.refclassid='pg_catalog.pg_class'::regclass AND d.refobjid=target_table
     AND d.refobjsubid=target_attnum)
 ) x;
 FOR item IN SELECT value FROM jsonb_array_elements(policies) LOOP
  EXECUTE format('DROP POLICY %I ON %I.%I',item->>'policy_name',item->>'schema_name',item->>'table_name');
 END LOOP;
 ALTER TABLE public.results ALTER COLUMN canonical_value TYPE numeric;
 FOR item IN SELECT value FROM jsonb_array_elements(policies) LOOP
  SELECT string_agg(CASE WHEN r.value::oid=0 THEN 'PUBLIC' ELSE format('%I',pg_catalog.pg_get_userbyid(r.value::oid)) END,', ' ORDER BY r.ordinality)
   INTO role_list FROM jsonb_array_elements_text(item->'role_ids') WITH ORDINALITY r(value,ordinality);
  EXECUTE format('CREATE POLICY %I ON %I.%I AS %s FOR %s TO %s%s%s',
   item->>'policy_name',item->>'schema_name',item->>'table_name',
   CASE WHEN (item->>'permissive')::boolean THEN 'PERMISSIVE' ELSE 'RESTRICTIVE' END,
   CASE item->>'command' WHEN '*' THEN 'ALL' WHEN 'r' THEN 'SELECT' WHEN 'a' THEN 'INSERT' WHEN 'w' THEN 'UPDATE' WHEN 'd' THEN 'DELETE' END,
   role_list,
   CASE WHEN item->>'using_expression' IS NULL THEN '' ELSE format(' USING (%s)',item->>'using_expression') END,
   CASE WHEN item->>'check_expression' IS NULL THEN '' ELSE format(' WITH CHECK (%s)',item->>'check_expression') END);
  IF item->>'policy_comment' IS NOT NULL THEN
   EXECUTE format('COMMENT ON POLICY %I ON %I.%I IS %L',item->>'policy_name',item->>'schema_name',item->>'table_name',item->>'policy_comment');
  END IF;
  SELECT p.polpermissive AS permissive,p.polcmd::text AS command,to_jsonb(p.polroles) AS role_ids,
    pg_catalog.pg_get_expr(p.polqual,p.polrelid) AS using_expression,
    pg_catalog.pg_get_expr(p.polwithcheck,p.polrelid) AS check_expression,
    pg_catalog.obj_description(p.oid,'pg_policy') AS policy_comment
   INTO STRICT current_policy FROM pg_catalog.pg_policy p
   WHERE p.polrelid=(item->>'relation_id')::oid AND p.polname=item->>'policy_name';
  IF current_policy.permissive IS DISTINCT FROM (item->>'permissive')::boolean
   OR current_policy.command IS DISTINCT FROM item->>'command'
   OR current_policy.role_ids IS DISTINCT FROM item->'role_ids'
   OR current_policy.using_expression IS DISTINCT FROM item->>'using_expression'
   OR current_policy.check_expression IS DISTINCT FROM item->>'check_expression'
   OR current_policy.policy_comment IS DISTINCT FROM item->>'policy_comment' THEN
   RAISE EXCEPTION 'Precision migration could not preserve policy %',item->>'policy_name';
  END IF;
 END LOOP;
END;
$precision$;
ALTER TABLE public.results ADD CONSTRAINT results_canonical_precision_check CHECK (
 canonical_value IS NULL OR (
 canonical_value BETWEEN -999999.999999 AND 999999.999999
 AND canonical_value=round(canonical_value,CASE WHEN is_calculated THEN 9 ELSE 6 END)
 ));
-- v1 proof identities remain valid. v2 uses the same factors, but stores
-- exact unrounded output; explicit version distinguishes the storage policy.
ALTER TABLE public.result_calculation_provenance
 DROP CONSTRAINT result_calculation_provenance_formula_version_check,
 ADD CONSTRAINT result_calculation_provenance_formula_version_check CHECK (
  (rule_id IN ('CALC_TH','CALC_CA_H','CALC_MG_H') AND formula_version IN ('hardness-v1','hardness-v2')) OR
  (rule_id IN ('CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN') AND formula_version IN ('mass-balance-v1','mass-balance-v2')));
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
 concentration numeric; calculated numeric:=0; proof_id uuid; unit_shift integer;
 output_aliases text[]; target_units text[]:=ARRAY['mg/L as CaCO₃','mg/L as CaCO3'];
 formula text:='hardness-v2'; src_aliases text[]; opposite_aliases text[]; allowed_units text[]; val jsonb; meta jsonb;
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
  WHEN 'CALC_TDS_CHECK' THEN required_elements:=ARRAY['TS','TSS']; output_aliases:=ARRAY['tds (calc)','tds calc','calculated total dissolved solids']; target_units:=ARRAY['mg/L']; formula:='mass-balance-v2';
  WHEN 'CALC_TS_CHECK' THEN required_elements:=ARRAY['TSS','TDS']; output_aliases:=ARRAY['ts (calc)','ts calc','calculated total solids']; target_units:=ARRAY['mg/L']; formula:='mass-balance-v2';
  WHEN 'CALC_ORG_N' THEN required_elements:=ARRAY['TKN','NH3-N']; output_aliases:=ARRAY['org-n','organic nitrogen']; target_units:=ARRAY['mg/L as N']; formula:='mass-balance-v2';
  WHEN 'CALC_TN' THEN required_elements:=ARRAY['TKN','NO3-N','NO2-N']; output_aliases:=ARRAY['tn','total nitrogen']; target_units:=ARRAY['mg/L as N']; formula:='mass-balance-v2';
  ELSE RAISE EXCEPTION 'Method is not an authorized fixed calculation' USING ERRCODE='23514';
 END CASE;
 IF cfg.matrix IS DISTINCT FROM sample_row.matrix OR param.result_type<>'numeric'
  OR NOT coalesce(lower(btrim(param.abbreviation))=ANY(output_aliases) AND lower(btrim(param.name))=ANY(output_aliases),false)
  OR NOT coalesce(cfg.canonical_unit=ANY(target_units),false)
  OR cfg.decimal_places IS NULL OR cfg.decimal_places NOT BETWEEN 0 AND 10
  OR (cfg.significant_figures IS NOT NULL AND cfg.significant_figures NOT BETWEEN 1 AND 15) THEN
  RAISE EXCEPTION 'Calculation target must have matching matrix, analyte, unit and valid configured reporting precision' USING ERRCODE='23514';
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
  -- Use the approved revision, not today's mutable catalogue or client conversion.
  unit_shift:=public.measured_entry_unit_exponent(val->>'entered_unit',meta->>'canonical_unit');
  IF meta->>'parameter_config_id' IS DISTINCT FROM src.parameter_config_id::text
   OR meta->>'parameter_id' IS DISTINCT FROM src_cfg.parameter_id::text
   OR coalesce(lower(btrim(meta->>'parameter_abbr'))=ANY(opposite_aliases),false)
   OR coalesce(lower(btrim(meta->>'parameter_name'))=ANY(opposite_aliases),false)
   OR meta->>'matrix' IS DISTINCT FROM sample_row.matrix::text
   OR NOT coalesce((lower(btrim(meta->>'parameter_abbr'))=ANY(src_aliases) OR lower(btrim(meta->>'parameter_name'))=ANY(src_aliases)),false)
   OR NOT coalesce((meta->>'canonical_unit')=ANY(allowed_units),false)
   OR left(upper(btrim(coalesce(meta->>'method_code',''))),5)='CALC_'
   OR val->>'canonical_unit' IS DISTINCT FROM meta->>'canonical_unit'
   OR unit_shift IS NULL
   OR (val->>'entered_unit' IS DISTINCT FROM meta->>'canonical_unit'
     AND NOT coalesce(jsonb_typeof(meta->'allowed_units')='array'
       AND (meta->'allowed_units') ? (val->>'entered_unit'),false))
   OR length(val->>'entered_value')>256
   OR val->>'qualifier' IS NOT NULL OR val->'is_below_mdl' IS DISTINCT FROM 'false'::jsonb
   OR val->'is_calculated' IS DISTINCT FROM 'false'::jsonb
   OR jsonb_typeof(val->'canonical_value') IS DISTINCT FROM 'number'
   OR jsonb_typeof(meta->'mdl') IS DISTINCT FROM 'number' OR jsonb_typeof(meta->'loq') IS DISTINCT FROM 'number'
   OR NOT coalesce((val->>'entered_value') ~ '^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$',false) THEN
    RAISE EXCEPTION 'Input is censored, unverified, ambiguous or on an unsupported reporting basis' USING ERRCODE='23514';
  END IF;
  IF abs(coalesce(substring(val->>'entered_value' FROM '[eE]([+-]?[0-9]+)$'),'0')::numeric)>400 THEN
   RAISE EXCEPTION 'Calculation input exponent is out of range' USING ERRCODE='23514';
  END IF;
  concentration:=(val->>'canonical_value')::numeric;
  IF concentration<0 OR concentration>9007199254740991 OR concentration IS DISTINCT FROM (val->>'entered_value')::numeric * ('1e'||unit_shift::text)::numeric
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
 -- Keep exact input arithmetic and output evidence. The snapshot's configured
 -- reporting precision is applied by the common entry/review/certificate formatter.
 calculated:=trim_scale(calculated);
 IF calculated<>round(calculated,9) OR calculated>999999.999999 OR cfg.mdl<0 OR cfg.loq<cfg.mdl OR calculated<greatest(cfg.mdl,cfg.loq)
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
