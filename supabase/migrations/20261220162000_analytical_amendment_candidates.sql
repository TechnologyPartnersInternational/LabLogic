-- #15 REP-06: immutable analyst correction candidates, not an alteration of a
-- released row. Use exactly the same measured-entry parser as ordinary drafts.
CREATE FUNCTION public.parse_measured_entry_evidence(_raw text,_result_type text,_canonical_unit text,
 _mdl numeric,_loq numeric,_min_value numeric,_max_value numeric)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path='' AS $parse$
DECLARE
 raw text:=nullif(regexp_replace(coalesce(_raw,''),'^[[:space:]]+|[[:space:]]+$','','g'),'');
 token text;
 literal text;
 notation text[];
 exponent text;
 bound text;
 parsed numeric;
 as_float double precision;
 expected_value numeric;
 expected_qualifier text;
 expected_below boolean:=false;
 count_type boolean;
BEGIN
 IF raw IS NULL OR char_length(raw)>256 THEN
  RAISE EXCEPTION 'A complete measured value of at most 256 characters is required' USING ERRCODE='23514';
 END IF;
 token:=lower(raw);
 count_type:=_result_type IN ('cfu','mpn');
 IF _result_type='text' THEN
   NULL; -- Text carries neither a numeric point nor a scientific qualifier.
 ELSIF _result_type='presence_absence' THEN
   IF token NOT IN ('present','absent') THEN
     RAISE EXCEPTION 'Enter Present or Absent' USING ERRCODE='23514';
   END IF;
   expected_qualifier:=token;
 ELSIF _result_type IN ('numeric','cfu','mpn') THEN
   IF token='nd' THEN
     expected_qualifier:='ND';
     expected_below:=true;
   ELSIF count_type AND token='tntc' THEN
     expected_qualifier:='TNTC';
   ELSE
     bound:=substring(raw from '^([<>])');
     literal:=CASE WHEN bound IS NULL THEN raw ELSE regexp_replace(substr(raw,2),'^[[:space:]]+','','g') END;
     IF count_type THEN
       notation:=regexp_match(literal,'^([+-]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+))[[:space:]]*[x×][[:space:]]*10[[:space:]]*[\^][[:space:]]*([+-]?[0-9]+)$','i');
       IF notation IS NOT NULL THEN literal:=notation[1] || 'e' || notation[2]; END IF;
     END IF;
     IF literal !~* '^[+-]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)(?:e[+-]?[0-9]+)?$' THEN
       RAISE EXCEPTION 'Enter a complete number, ND or a numeric reporting limit' USING ERRCODE='23514';
     END IF;
     exponent:=substring(literal from '[eE]([+-]?[0-9]+)$');
     IF exponent IS NOT NULL AND abs(exponent::numeric)>400 THEN
       RAISE EXCEPTION 'Result exponent is outside the supported numeric range' USING ERRCODE='23514';
     END IF;
     BEGIN
       parsed:=literal::numeric;
       as_float:=literal::double precision;
     EXCEPTION WHEN numeric_value_out_of_range OR invalid_text_representation THEN
       RAISE EXCEPTION 'Result is outside the supported numeric range' USING ERRCODE='23514';
     END;
     IF abs(parsed)>9007199254740991 OR (parsed<>0 AND as_float=0) THEN
       RAISE EXCEPTION 'Result is outside the supported numeric range' USING ERRCODE='23514';
     END IF;
     IF (count_type OR bound IS NOT NULL) AND parsed<0 THEN
       RAISE EXCEPTION 'Counts and reporting limits cannot be negative' USING ERRCODE='23514';
     END IF;
     IF bound IS NOT NULL THEN
       expected_qualifier:=bound;
       expected_below:=bound='<' AND parsed<=_mdl;
     ELSE
       IF abs(parsed)>999999.999999 OR parsed<>round(parsed,6) THEN
         RAISE EXCEPTION 'Result exceeds the current database precision or range; no rounding was applied' USING ERRCODE='23514';
       END IF;
       IF (_min_value IS NOT NULL AND parsed<_min_value)
          OR (_max_value IS NOT NULL AND parsed>_max_value) THEN
         RAISE EXCEPTION 'Result is outside its configured range' USING ERRCODE='23514';
       END IF;
       expected_value:=parsed;
       expected_below:=_mdl>0 AND parsed<_mdl;
       expected_qualifier:=CASE WHEN expected_below THEN 'below_mdl'
         WHEN _loq>0 AND parsed<_loq THEN 'below_loq' ELSE NULL END;
     END IF;
   END IF;
 ELSE
   RAISE EXCEPTION 'Unknown result type' USING ERRCODE='23514';
 END IF;

 RETURN jsonb_build_object('entered_value',raw,'entered_unit',_canonical_unit,
  'canonical_value',expected_value,'canonical_unit',_canonical_unit,
  'qualifier',expected_qualifier,'is_below_mdl',expected_below);
END;
$parse$;
REVOKE ALL ON FUNCTION public.parse_measured_entry_evidence(text,text,text,numeric,numeric,numeric,numeric) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.parse_measured_entry_evidence(text,text,text,numeric,numeric,numeric,numeric) TO authenticated,service_role;

CREATE OR REPLACE FUNCTION public.guard_measured_entry_representation()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $entry$
DECLARE
 cfg record;
 raw text;
 parsed_entry jsonb;
BEGIN
 -- The existing workflow guard authorizes the write before this trigger.
 -- Only offline privileged fixture/migration sessions have no actor.
 IF current_user IN ('postgres','supabase_admin') AND auth.uid() IS NULL THEN RETURN NEW; END IF;
 IF NEW.is_calculated IS TRUE OR NEW.status <> 'draft' THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN
   -- Review rejection/reopening and metadata-only edits retain their exact
   -- historical evidence. Do not reclassify it using today's thresholds.
   IF OLD.status <> 'draft' OR
      ROW(NEW.entered_value,NEW.canonical_value,NEW.entered_unit,NEW.canonical_unit,NEW.qualifier,NEW.is_below_mdl)
      IS NOT DISTINCT FROM
      ROW(OLD.entered_value,OLD.canonical_value,OLD.entered_unit,OLD.canonical_unit,OLD.qualifier,OLD.is_below_mdl)
   THEN RETURN NEW; END IF;
 END IF;
 raw:=nullif(regexp_replace(coalesce(NEW.entered_value,''),'^[[:space:]]+|[[:space:]]+$','','g'),'');
 IF raw IS NULL THEN
   IF NEW.canonical_value IS NOT NULL OR NEW.qualifier IS NOT NULL OR coalesce(NEW.is_below_mdl,false) THEN
     RAISE EXCEPTION 'Blank result must not carry analytical values or qualifiers' USING ERRCODE='23514';
   END IF;
   NEW.entered_value:=NULL;
   NEW.entered_unit:=NULL;
   NEW.canonical_unit:=NULL;
   NEW.is_below_mdl:=false;
   NEW.entered_at:=NULL;
   RETURN NEW;
 END IF;
 IF char_length(raw)>256 THEN
   RAISE EXCEPTION 'Result exceeds 256 characters' USING ERRCODE='23514';
 END IF;
 SELECT p.result_type::text AS result_type,c.canonical_unit,c.mdl,c.loq,c.min_value,c.max_value
 INTO cfg FROM public.parameter_configs c JOIN public.parameters p
 ON p.id=c.parameter_id AND p.organization_id=c.organization_id
 WHERE c.id=NEW.parameter_config_id AND c.organization_id=NEW.organization_id
   AND c.organization_id=public.get_my_org_id();
 IF NOT FOUND THEN
   RAISE EXCEPTION 'Result configuration is unavailable' USING ERRCODE='23514';
 END IF;
 -- Both current measured-entry clients record the configured unit, with no
 -- implicit conversion. A new direct entry may omit it, but cannot invent one.
 IF (NEW.entered_unit IS NOT NULL AND NEW.entered_unit IS DISTINCT FROM cfg.canonical_unit)
    OR (NEW.canonical_unit IS NOT NULL AND NEW.canonical_unit IS DISTINCT FROM cfg.canonical_unit) THEN
   RAISE EXCEPTION 'Result unit differs from the configured reporting unit' USING ERRCODE='23514';
 END IF;
 parsed_entry:=public.parse_measured_entry_evidence(raw,cfg.result_type,cfg.canonical_unit,cfg.mdl,cfg.loq,cfg.min_value,cfg.max_value);
 IF NEW.canonical_value IS DISTINCT FROM (parsed_entry->>'canonical_value')::numeric
    OR NEW.qualifier IS DISTINCT FROM parsed_entry->>'qualifier'
    OR NEW.is_below_mdl IS DISTINCT FROM (parsed_entry->>'is_below_mdl')::boolean THEN
   RAISE EXCEPTION 'Recorded value, numeric representation or qualifier disagree; re-enter the result' USING ERRCODE='23514';
 END IF;
 NEW.entered_value:=raw;
 NEW.entered_unit:=cfg.canonical_unit;
 NEW.canonical_unit:=cfg.canonical_unit;
 RETURN NEW;
END;
$entry$;

REVOKE ALL ON FUNCTION public.guard_measured_entry_representation() FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE public.analytical_amendment_candidates (
 request_id uuid NOT NULL REFERENCES public.analytical_amendment_requests(id) ON DELETE RESTRICT,
 result_id uuid NOT NULL REFERENCES public.results(id) ON DELETE RESTRICT,
 revision integer NOT NULL CHECK(revision BETWEEN 1 AND 10000),
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 project_id uuid NOT NULL REFERENCES public.issued_certificates(project_id) ON DELETE RESTRICT,
 source_version integer NOT NULL CHECK(source_version BETWEEN 1 AND 999),
 source_pdf_sha256 text NOT NULL CHECK(source_pdf_sha256 ~ '^[a-f0-9]{64}$'),
 original_row jsonb NOT NULL CHECK(jsonb_typeof(original_row)='object'),
 proposed_value jsonb NOT NULL CHECK(jsonb_typeof(proposed_value)='object'),
 method_context jsonb NOT NULL CHECK(jsonb_typeof(method_context)='object'),
 recorded_by uuid NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 2000),
 PRIMARY KEY(request_id,result_id,revision)
);
ALTER TABLE public.analytical_amendment_candidates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.analytical_amendment_candidates FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.guard_analytical_amendment_candidate() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $immutable$
BEGIN
 RAISE EXCEPTION 'Analytical correction candidate history is immutable' USING ERRCODE='42501';
END;
$immutable$;
REVOKE ALL ON FUNCTION public.guard_analytical_amendment_candidate() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_analytical_amendment_candidate BEFORE UPDATE OR DELETE ON public.analytical_amendment_candidates
 FOR EACH ROW EXECUTE FUNCTION public.guard_analytical_amendment_candidate();

-- Both read and write use this exact actor/tenant/department scope.
CREATE FUNCTION public.analytical_amendment_analyst_scope(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid)
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $scope$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
 OR NOT EXISTS(SELECT 1 FROM public.profiles p JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=p.organization_id
  JOIN public.departments d ON d.id=_department_id AND d.organization_id=lab
  WHERE p.id=actor AND p.organization_id=lab AND p.deactivated_at IS NULL AND nullif(btrim(p.full_name),'') IS NOT NULL
   AND u.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst')
   AND (u.department_id=d.id OR (u.department_id IS NULL AND replace(d.slug,'-','_') IN ('wet_chemistry','instrumentation','microbiology')
    AND (u.lab_section::text=replace(d.slug,'-','_') OR (u.lab_section IS NULL AND u.role::text=replace(d.slug,'-','_')||'_analyst')))))
 OR NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab AND p.status='completed'
  AND (p.released_at IS NOT NULL OR p.results_issued_date IS NOT NULL)) THEN
  RAISE EXCEPTION 'Assigned laboratory analyst required' USING ERRCODE='42501';
 END IF;
 RETURN lab;
END;
$scope$;
REVOKE ALL ON FUNCTION public.analytical_amendment_analyst_scope(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.analytical_amendment_analyst_rows(_lab uuid,_project_id uuid,_department_id uuid)
RETURNS TABLE(request_id uuid,result_id uuid,source_version integer,source_pdf_sha256 text,source_row jsonb,
 sample_label text,parameter_config_id uuid,request_reason text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $rows$
 SELECT a.id,r.id,a.source_version,a.source_pdf_sha256,v,s.sample_id,r.parameter_config_id,a.reason
 FROM public.analytical_amendment_requests a
 CROSS JOIN LATERAL jsonb_array_elements(a.source_rows) v
 CROSS JOIN LATERAL public.analytical_amendment_latest(_lab,_project_id) latest
 JOIN public.results r ON r.id=(v->>'result_id')::uuid AND r.organization_id=_lab
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=_lab AND s.project_id=_project_id
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=_lab AND c.matrix=s.matrix
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=_lab
 JOIN public.departments d ON d.id=_department_id AND d.organization_id=_lab
 WHERE a.organization_id=_lab AND a.project_id=_project_id AND a.cancelled_at IS NULL
 AND a.source_version=latest.version AND a.source_pdf_sha256=latest.pdf_sha256
 AND s.status='released' AND r.status='approved' AND r.is_calculated IS NOT TRUE
 AND v->'analytical_value'->>'is_calculated'='false'
 AND r.entered_by=auth.uid() AND public.result_department_role(r.parameter_config_id,false)
 AND (p.department_id=d.id OR (p.department_id IS NULL AND replace(d.slug,'-','_') IN ('wet_chemistry','instrumentation','microbiology')
  AND p.lab_section::text=replace(d.slug,'-','_')))
 AND (v->'metadata'->>'parameter_config_id')::uuid=r.parameter_config_id
$rows$;
REVOKE ALL ON FUNCTION public.analytical_amendment_analyst_rows(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.get_analytical_amendment_work_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $work$
DECLARE lab uuid; answer jsonb;
BEGIN
 lab:=public.analytical_amendment_analyst_scope(_expected_actor,_expected_lab,_project_id,_department_id);
 SELECT jsonb_build_object('actor_id',auth.uid(),'organization_id',lab,'project_id',_project_id,'department_id',_department_id,
 'rows',coalesce(jsonb_agg(jsonb_build_object('request_id',x.request_id,'result_id',x.result_id,
  'source_version',x.source_version,'source_pdf_sha256',x.source_pdf_sha256,'sample',x.sample_label,
  'parameter',x.source_row->'metadata'->>'parameter_name','source_value',x.source_row->'analytical_value'->>'entered_value',
  'unit',x.source_row->'analytical_value'->>'entered_unit','request_reason',x.request_reason,
  'revision',coalesce(c.revision,0),'candidate_value',c.proposed_value->>'entered_value','candidate_reason',c.reason)
  ORDER BY x.sample_label,x.result_id),'[]'::jsonb))
 INTO answer FROM public.analytical_amendment_analyst_rows(lab,_project_id,_department_id) x
 LEFT JOIN LATERAL(SELECT y.revision,y.proposed_value,y.reason FROM public.analytical_amendment_candidates y
   WHERE y.organization_id=lab AND y.request_id=x.request_id AND y.result_id=x.result_id ORDER BY y.revision DESC LIMIT 1) c ON true;
 IF octet_length(answer::text)>5000000 THEN RAISE EXCEPTION 'Correction work register too large' USING ERRCODE='54000'; END IF;
 RETURN answer;
END;
$work$;
REVOKE ALL ON FUNCTION public.get_analytical_amendment_work_for_actor(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_analytical_amendment_work_for_actor(uuid,uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION public.record_analytical_amendment_candidate_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,
 _request_id uuid,_result_id uuid,_source_version integer,_source_pdf_sha256 text,_expected_revision integer,_value text,_reason text)
RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $candidate$
DECLARE lab uuid; source record; cfg record; prior record; previous_revision integer; proposal jsonb;
 why text:=regexp_replace(coalesce(_reason,''),'^[[:space:]]+|[[:space:]]+$','','g');
BEGIN
 lab:=public.analytical_amendment_analyst_scope(_expected_actor,_expected_lab,_project_id,_department_id);
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Read committed required' USING ERRCODE='25001'; END IF;
 IF _request_id IS NULL OR _result_id IS NULL OR _source_version IS NULL OR _source_pdf_sha256 IS NULL OR
  _source_pdf_sha256 !~ '^[a-f0-9]{64}$' OR _expected_revision IS NULL OR _expected_revision NOT BETWEEN 0 AND 9999
  OR length(why) NOT BETWEEN 1 AND 2000 THEN
  RAISE EXCEPTION 'Exact source, revision and reason required' USING ERRCODE='22023';
 END IF;
 -- All amendment intake/cancellation/store operations serialize on this lock.
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
 PERFORM public.analytical_amendment_analyst_scope(_expected_actor,_expected_lab,_project_id,_department_id);
 SELECT * INTO source FROM public.analytical_amendment_analyst_rows(lab,_project_id,_department_id) x
 WHERE x.request_id=_request_id AND x.result_id=_result_id AND x.source_version=_source_version AND x.source_pdf_sha256=_source_pdf_sha256;
 IF NOT FOUND THEN RAISE EXCEPTION 'Assigned current measured correction unavailable' USING ERRCODE='42501'; END IF;
 SELECT c.*,p.result_type::text AS result_type,p.department_id,m.code AS method_code,m.name AS method_name
 INTO cfg FROM public.parameter_configs c JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
 JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
 WHERE c.id=source.parameter_config_id AND c.organization_id=lab FOR SHARE OF c,p,m;
 IF NOT FOUND OR cfg.method_id IS DISTINCT FROM (source.source_row->'metadata'->>'method_id')::uuid
 OR cfg.canonical_unit IS DISTINCT FROM source.source_row->'metadata'->>'canonical_unit'
 OR cfg.matrix::text IS DISTINCT FROM source.source_row->'metadata'->>'matrix'
 OR cfg.updated_at IS DISTINCT FROM (source.source_row->'metadata'->>'config_updated_at')::timestamptz
 OR upper(btrim(cfg.method_code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2') THEN
  RAISE EXCEPTION 'Issued method configuration changed or requires calculated correction' USING ERRCODE='23514';
 END IF;
 SELECT y.revision,y.proposed_value INTO prior FROM public.analytical_amendment_candidates y
 WHERE y.request_id=_request_id AND y.result_id=_result_id AND y.organization_id=lab ORDER BY y.revision DESC LIMIT 1;
 previous_revision:=coalesce(prior.revision,0);
 IF previous_revision<>_expected_revision THEN RAISE EXCEPTION 'Correction candidate changed; reload' USING ERRCODE='40001'; END IF;
 proposal:=public.parse_measured_entry_evidence(_value,cfg.result_type,cfg.canonical_unit,cfg.mdl,cfg.loq,cfg.min_value,cfg.max_value);
 IF proposal->>'entered_value' IS NOT DISTINCT FROM coalesce(prior.proposed_value->>'entered_value',source.source_row->'analytical_value'->>'entered_value') THEN
  RAISE EXCEPTION 'Enter a revised analytical value' USING ERRCODE='23514';
 END IF;
 INSERT INTO public.analytical_amendment_candidates(request_id,result_id,revision,organization_id,project_id,
  source_version,source_pdf_sha256,original_row,proposed_value,method_context,recorded_by,reason)
 VALUES(_request_id,_result_id,previous_revision+1,lab,_project_id,_source_version,_source_pdf_sha256,
  source.source_row,proposal,to_jsonb(cfg),auth.uid(),why);
 RETURN previous_revision+1;
END;
$candidate$;
REVOKE ALL ON FUNCTION public.record_analytical_amendment_candidate_for_actor(uuid,uuid,uuid,uuid,uuid,uuid,integer,text,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.record_analytical_amendment_candidate_for_actor(uuid,uuid,uuid,uuid,uuid,uuid,integer,text,integer,text,text) TO authenticated;
