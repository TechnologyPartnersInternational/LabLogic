CREATE OR REPLACE FUNCTION public.create_parameter_with_matrices(_expected_actor uuid, _expected_lab uuid, _parameter jsonb, _configs jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE actor uuid := auth.uid(); lab uuid := public.get_my_org_id();
  p public.parameters%ROWTYPE; c public.parameter_configs%ROWTYPE; item jsonb; new_id uuid;
BEGIN
  IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
     OR lab IS DISTINCT FROM _expected_lab OR NOT coalesce(public.is_admin(actor), false) THEN
    RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE = '42501';
  END IF;
  IF jsonb_typeof(_parameter) IS DISTINCT FROM 'object' OR jsonb_typeof(_configs) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Parameter and matrix configurations are required' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_configs) NOT BETWEEN 1 AND (cardinality(enum_range(NULL::public.matrix_type)) - 1) OR
     (SELECT count(DISTINCT value->>'matrix') FROM jsonb_array_elements(_configs)) <> jsonb_array_length(_configs) THEN
    RAISE EXCEPTION 'Select one or more distinct matrices' USING ERRCODE = '23514';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(lab::text, 97));
  SELECT * INTO p FROM jsonb_populate_record(NULL::public.parameters, _parameter);
  IF coalesce(length(btrim(p.name)),0) NOT BETWEEN 2 AND 100
     OR coalesce(length(btrim(p.abbreviation)),0) NOT BETWEEN 1 AND 20
     OR coalesce(length(btrim(p.analyte_group)),0) NOT BETWEEN 1 AND 50
     OR p.lab_section IS NULL OR p.result_type IS NULL OR length(p.cas_number)>50 THEN
    RAISE EXCEPTION 'Complete parameter details before creating tests' USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM public.parameters e WHERE e.organization_id=lab AND e.lab_section=p.lab_section
             AND lower(btrim(e.name))=lower(btrim(p.name))) THEN
    RAISE EXCEPTION 'Parameter already exists; configure its matrix from the library' USING ERRCODE = '23505';
  END IF;
  INSERT INTO public.parameters (name,abbreviation,lab_section,analyte_group,result_type,cas_number,organization_id)
  VALUES (btrim(p.name),btrim(p.abbreviation),p.lab_section,btrim(p.analyte_group),p.result_type,nullif(btrim(p.cas_number),''),lab)
  RETURNING id INTO new_id;
  FOR item IN SELECT value FROM jsonb_array_elements(_configs) LOOP
    SELECT * INTO c FROM jsonb_populate_record(NULL::public.parameter_configs,item);
    IF c.matrix IS NULL OR c.matrix='water' OR c.method_id IS NULL
       OR NOT EXISTS (SELECT 1 FROM public.methods m WHERE m.id=c.method_id AND m.organization_id=lab)
       OR nullif(btrim(c.canonical_unit),'') IS NULL OR c.mdl IS NULL OR c.loq IS NULL
       OR c.mdl<0 OR c.loq<c.mdl OR c.decimal_places IS NULL OR c.report_below_mdl_as IS NULL THEN
      RAISE EXCEPTION 'Provide a laboratory method, specific matrix, reporting unit and valid limits' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.parameter_configs (parameter_id,matrix,method_id,canonical_unit,mdl,loq,min_value,max_value,decimal_places,report_below_mdl_as,organization_id)
    VALUES (new_id,c.matrix,c.method_id,btrim(c.canonical_unit),c.mdl,c.loq,c.min_value,c.max_value,c.decimal_places,c.report_below_mdl_as,lab);
  END LOOP;
  RETURN new_id;
END;
$$;
REVOKE ALL ON FUNCTION public.create_parameter_with_matrices(uuid,uuid,jsonb,jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_parameter_with_matrices(uuid,uuid,jsonb,jsonb) TO authenticated;

CREATE FUNCTION public.guard_reference_only_method()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.methods m WHERE m.id = NEW.method_id
      AND m.description LIKE 'Setup reference only.%'
  ) THEN
    RAISE EXCEPTION 'Select a validated laboratory analytical method, not a setup-only reference' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_reference_only_method() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER guard_reference_only_method
BEFORE INSERT OR UPDATE OF method_id ON public.parameter_configs
FOR EACH ROW EXECUTE FUNCTION public.guard_reference_only_method();

CREATE FUNCTION public.configure_starter_matrix_tests(_expected_actor uuid, _expected_lab uuid, _matrix public.matrix_type, _configs jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE actor uuid := auth.uid(); lab uuid := public.get_my_org_id();
  c public.parameter_configs%ROWTYPE; item jsonb; added integer := 0;
BEGIN
  IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
     OR NOT coalesce(public.is_admin(actor), false) THEN
    RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE = '42501';
  END IF;
  IF _matrix IS NULL OR _matrix = 'water' OR jsonb_typeof(_configs) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Specific matrix and configurations required' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_configs) NOT BETWEEN 1 AND 100 OR
     (SELECT count(DISTINCT value->>'parameter_id') FROM jsonb_array_elements(_configs)) <> jsonb_array_length(_configs) THEN
    RAISE EXCEPTION 'Select distinct starter tests' USING ERRCODE = '23514';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(lab::text,97));
  FOR item IN SELECT value FROM jsonb_array_elements(_configs) LOOP
    SELECT * INTO c FROM jsonb_populate_record(NULL::public.parameter_configs,item);
    IF NOT EXISTS (
      SELECT 1 FROM public.parameters p JOIN public.starter_matrix_profiles sp
        ON lower(btrim(sp.parameter_name)) = lower(btrim(p.name)) AND sp.lab_section = p.lab_section AND sp.matrix = _matrix
      WHERE p.id=c.parameter_id AND p.organization_id=lab
    ) OR NOT EXISTS (
      SELECT 1 FROM public.methods m WHERE m.id=c.method_id AND m.organization_id=lab
        AND coalesce(m.description,'') NOT LIKE 'Setup reference only.%'
    ) OR EXISTS (
      SELECT 1 FROM public.parameter_configs e
      WHERE e.organization_id=lab AND e.parameter_id=c.parameter_id AND e.matrix=_matrix
    ) OR nullif(btrim(c.canonical_unit),'') IS NULL OR c.mdl IS NULL OR c.loq IS NULL
      OR c.mdl<0 OR c.loq<c.mdl OR c.decimal_places IS NULL OR c.report_below_mdl_as IS NULL THEN
      RAISE EXCEPTION 'Use unconfigured starter tests, validated laboratory methods, reporting units and explicit valid limits' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.parameter_configs (parameter_id,matrix,method_id,canonical_unit,mdl,loq,min_value,max_value,decimal_places,report_below_mdl_as,organization_id)
    VALUES (c.parameter_id,_matrix,c.method_id,btrim(c.canonical_unit),c.mdl,c.loq,c.min_value,c.max_value,c.decimal_places,c.report_below_mdl_as,lab);
    added := added + 1;
  END LOOP;
  RETURN added;
END;
$$;
REVOKE ALL ON FUNCTION public.configure_starter_matrix_tests(uuid,uuid,public.matrix_type,jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.configure_starter_matrix_tests(uuid,uuid,public.matrix_type,jsonb) TO authenticated;
