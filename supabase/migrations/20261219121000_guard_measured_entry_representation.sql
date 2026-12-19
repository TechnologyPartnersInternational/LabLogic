-- #25 RES-06/07/08/09/13: enforce the same measured-entry representation
-- at the database boundary, not only in the browser or bulk importer.
-- No change to existing rows, prior approvals, calculated evidence or policies.
CREATE FUNCTION public.guard_measured_entry_representation()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $entry$
DECLARE
 cfg record;
 raw text;
 token text;
 literal text;
 notation text[];
 exponent text;
 bound text;
 parsed numeric;
 as_float double precision;
 expected_value numeric;
 expected_qualifier text;
 expected_below boolean := false;
 count_type boolean;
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
 token:=lower(raw);
 count_type:=cfg.result_type IN ('cfu','mpn');
 IF cfg.result_type='text' THEN
   NULL; -- Text carries neither a numeric point nor a scientific qualifier.
 ELSIF cfg.result_type='presence_absence' THEN
   IF token NOT IN ('present','absent') THEN
     RAISE EXCEPTION 'Enter Present or Absent' USING ERRCODE='23514';
   END IF;
   expected_qualifier:=token;
 ELSIF cfg.result_type IN ('numeric','cfu','mpn') THEN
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
       expected_below:=bound='<' AND parsed<=cfg.mdl;
     ELSE
       IF abs(parsed)>999999.999999 OR parsed<>round(parsed,6) THEN
         RAISE EXCEPTION 'Result exceeds the current database precision or range; no rounding was applied' USING ERRCODE='23514';
       END IF;
       IF (cfg.min_value IS NOT NULL AND parsed<cfg.min_value)
          OR (cfg.max_value IS NOT NULL AND parsed>cfg.max_value) THEN
         RAISE EXCEPTION 'Result is outside its configured range' USING ERRCODE='23514';
       END IF;
       expected_value:=parsed;
       expected_below:=cfg.mdl>0 AND parsed<cfg.mdl;
       expected_qualifier:=CASE WHEN expected_below THEN 'below_mdl'
         WHEN cfg.loq>0 AND parsed<cfg.loq THEN 'below_loq' ELSE NULL END;
     END IF;
   END IF;
 ELSE
   RAISE EXCEPTION 'Unknown result type' USING ERRCODE='23514';
 END IF;
 IF NEW.canonical_value IS DISTINCT FROM expected_value
    OR NEW.qualifier IS DISTINCT FROM expected_qualifier
    OR NEW.is_below_mdl IS DISTINCT FROM expected_below THEN
   RAISE EXCEPTION 'Recorded value, numeric representation or qualifier disagree; re-enter the result' USING ERRCODE='23514';
 END IF;
 NEW.entered_value:=raw;
 NEW.entered_unit:=cfg.canonical_unit;
 NEW.canonical_unit:=cfg.canonical_unit;
 RETURN NEW;
END;
$entry$;
REVOKE ALL ON FUNCTION public.guard_measured_entry_representation() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zzzzz_guard_measured_entry_representation BEFORE INSERT OR UPDATE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.guard_measured_entry_representation();
