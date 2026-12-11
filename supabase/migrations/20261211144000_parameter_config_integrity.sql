-- Preserve legacy rows pending reviewed cleanup; enforce on new writes.
ALTER TABLE public.parameter_configs
  ADD CONSTRAINT parameter_config_limits_valid CHECK (
    (mdl >= 0 OR (mdl = -500 AND loq = -500 AND canonical_unit = 'mV'
      AND matrix IN ('surface_water','wastewater'))) 
    AND loq >= mdl AND mdl <> 'NaN'::numeric AND loq <> 'NaN'::numeric
    AND (min_value IS NULL OR min_value <> 'NaN'::numeric)
    AND (max_value IS NULL OR max_value <> 'NaN'::numeric)
    AND (min_value IS NULL OR max_value IS NULL OR max_value >= min_value)
    AND decimal_places BETWEEN 0 AND 10 AND btrim(canonical_unit) <> ''
  ) NOT VALID;
CREATE INDEX IF NOT EXISTS results_parameter_config_id_idx ON public.results(parameter_config_id);

-- Definer checks all references even if result RLS hides them. Table RLS remains.
CREATE FUNCTION public.guard_parameter_config_integrity()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF ROW(NEW.parameter_id, NEW.method_id, NEW.matrix, NEW.organization_id,
        NEW.canonical_unit, NEW.allowed_units, NEW.mdl, NEW.loq, NEW.min_value,
        NEW.max_value, NEW.decimal_places, NEW.report_below_mdl_as)
       IS NOT DISTINCT FROM
       ROW(OLD.parameter_id, OLD.method_id, OLD.matrix, OLD.organization_id,
        OLD.canonical_unit, OLD.allowed_units, OLD.mdl, OLD.loq, OLD.min_value,
        OLD.max_value, OLD.decimal_places, OLD.report_below_mdl_as) THEN
      RETURN NEW;
    END IF;
    -- Conflict with FK key-share locks from new results; concurrency test required.
    PERFORM 1 FROM public.parameter_configs WHERE id = OLD.id FOR UPDATE;
    IF EXISTS (SELECT 1 FROM public.results WHERE parameter_config_id = OLD.id) THEN
      RAISE EXCEPTION 'Assigned parameter configuration requires a controlled revision' USING ERRCODE = '23514';
    END IF;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.parameters p WHERE p.id = NEW.parameter_id
     AND p.organization_id IS NOT DISTINCT FROM NEW.organization_id)
     OR NOT EXISTS (SELECT 1 FROM public.methods m WHERE m.id = NEW.method_id
     AND m.organization_id IS NOT DISTINCT FROM NEW.organization_id) THEN
    RAISE EXCEPTION 'Parameter and method must belong to the configuration laboratory' USING ERRCODE = '23514';
  END IF;
  -- Retain the two existing signed-redox starter rows exactly when copied to a
  -- laboratory. These historical -500 limits are NOT approved detection limits.
  -- Do not silently change them to zero or allow arbitrary new negative limits.
  IF NEW.mdl < 0 THEN
    IF TG_OP <> 'INSERT' OR NOT EXISTS (
      SELECT 1 FROM public.parameter_configs starter
      JOIN public.parameters sp ON sp.id = starter.parameter_id AND sp.organization_id IS NULL
      JOIN public.methods sm ON sm.id = starter.method_id AND sm.organization_id IS NULL
      JOIN public.parameters p ON p.id = NEW.parameter_id AND p.organization_id = NEW.organization_id
      JOIN public.methods m ON m.id = NEW.method_id AND m.organization_id = NEW.organization_id
      WHERE starter.id IN ('53647f0c-7ce9-48b1-a8ed-d9617fa2a3af','c1000001-0001-0001-0001-000000000012')
        AND starter.organization_id IS NULL
        AND sp.name = p.name AND sp.lab_section = p.lab_section AND sp.abbreviation = p.abbreviation
        AND sm.code = m.code
        AND ROW(starter.matrix, starter.canonical_unit, starter.allowed_units, starter.mdl,
                starter.loq, starter.min_value, starter.max_value, starter.decimal_places,
                starter.report_below_mdl_as) IS NOT DISTINCT FROM
            ROW(NEW.matrix, NEW.canonical_unit, NEW.allowed_units, NEW.mdl,
                NEW.loq, NEW.min_value, NEW.max_value, NEW.decimal_places,
                NEW.report_below_mdl_as)
    ) THEN
      RAISE EXCEPTION 'Negative detection limit requires reviewed legacy remediation' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_parameter_config_integrity() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER guard_parameter_config_integrity BEFORE INSERT OR UPDATE ON public.parameter_configs
FOR EACH ROW EXECUTE FUNCTION public.guard_parameter_config_integrity();
