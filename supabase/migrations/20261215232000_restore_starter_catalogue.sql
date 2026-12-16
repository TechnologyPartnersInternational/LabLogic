-- Restore missing catalogue rows only after an explicit laboratory-admin request.
CREATE FUNCTION public.copy_starter_catalogue(_org_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE methods_added integer; parameters_added integer; configs_added integer;
BEGIN
  IF _org_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.organizations WHERE id = _org_id) THEN
    RAISE EXCEPTION 'A laboratory is required' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(_org_id::text, 97));
  INSERT INTO public.methods (code, name, organization, description, organization_id)
  SELECT code, name, organization, description, _org_id
  FROM public.methods
  WHERE organization_id IS NULL
  ON CONFLICT (organization_id, code) DO NOTHING;

  GET DIAGNOSTICS methods_added = ROW_COUNT;

  INSERT INTO public.parameters (name, abbreviation, lab_section, cas_number, analyte_group, result_type, department_id, organization_id)
  SELECT DISTINCT ON (t.name, t.lab_section)
    t.name, t.abbreviation, t.lab_section, t.cas_number, t.analyte_group, t.result_type, d.id, _org_id
  FROM public.parameters t
  LEFT JOIN public.departments td ON td.id = t.department_id
  LEFT JOIN public.departments d ON d.organization_id = _org_id AND d.slug = td.slug
  WHERE t.organization_id IS NULL
    AND NOT EXISTS (
      SELECT 1 FROM public.parameters p
      WHERE p.organization_id = _org_id AND lower(btrim(p.name)) = lower(btrim(t.name)) AND p.lab_section = t.lab_section
    )
  ORDER BY t.name, t.lab_section, t.created_at, t.id;

  GET DIAGNOSTICS parameters_added = ROW_COUNT;

  INSERT INTO public.parameter_configs (
    parameter_id, matrix, method_id, canonical_unit, allowed_units, mdl, loq,
    min_value, max_value, decimal_places, report_below_mdl_as, organization_id
  )
  SELECT DISTINCT ON (lp.id, c.matrix)
    lp.id, c.matrix, lm.id, c.canonical_unit, c.allowed_units, c.mdl, c.loq,
    c.min_value, c.max_value, c.decimal_places, c.report_below_mdl_as, _org_id
  FROM public.parameter_configs c
  JOIN public.parameters tp ON tp.id = c.parameter_id AND tp.organization_id IS NULL
  JOIN public.methods tm ON tm.id = c.method_id AND tm.organization_id IS NULL
  JOIN public.methods lm ON lm.organization_id = _org_id AND lm.code = tm.code
  CROSS JOIN LATERAL (
    SELECT p.id, p.name, p.abbreviation FROM public.parameters p
    WHERE p.organization_id = _org_id AND lower(btrim(p.name)) = lower(btrim(tp.name)) AND p.lab_section = tp.lab_section
    ORDER BY p.created_at, p.id
    LIMIT 1
  ) lp
  WHERE c.organization_id IS NULL
    AND (c.mdl >= 0 OR (lp.name = tp.name AND lp.abbreviation = tp.abbreviation AND c.id IN ('53647f0c-7ce9-48b1-a8ed-d9617fa2a3af','c1000001-0001-0001-0001-000000000012')))
    AND NOT EXISTS (
      SELECT 1 FROM public.parameter_configs other
      WHERE other.organization_id IS NULL AND other.parameter_id = tp.id
        AND other.matrix = c.matrix AND other.id <> c.id
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.parameter_configs e JOIN public.parameters ep ON ep.id=e.parameter_id
      WHERE ep.organization_id = _org_id AND lower(btrim(ep.name)) = lower(btrim(tp.name))
        AND ep.lab_section = tp.lab_section AND e.matrix = c.matrix
    )
  ORDER BY lp.id, c.matrix, c.created_at, c.id
  ON CONFLICT DO NOTHING;

  GET DIAGNOSTICS configs_added = ROW_COUNT;
  RETURN jsonb_build_object('methods', methods_added, 'parameters', parameters_added, 'configurations', configs_added);
END;
$$;
REVOKE ALL ON FUNCTION public.copy_starter_catalogue(uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.copy_starter_set(_org_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM public.copy_starter_catalogue(_org_id);
  INSERT INTO public.validation_rule_configs (rule_id, rule_name, category, description, enabled, thresholds, organization_id)
  SELECT rule_id, rule_name, category, description, enabled, thresholds, _org_id
  FROM public.validation_rule_configs
  WHERE organization_id IS NULL
  ON CONFLICT (organization_id, rule_id) DO NOTHING;
END;
$$;
REVOKE ALL ON FUNCTION public.copy_starter_set(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.copy_starter_set(uuid) TO service_role;

CREATE FUNCTION public.restore_starter_catalogue(_expected_actor uuid, _expected_lab uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE actor uuid := auth.uid(); lab uuid := public.get_my_org_id();
BEGIN
  IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
     OR lab IS DISTINCT FROM _expected_lab OR NOT coalesce(public.is_admin(actor), false) THEN
    RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE = '42501';
  END IF;
  RETURN public.copy_starter_catalogue(lab);
END;
$$;
REVOKE ALL ON FUNCTION public.restore_starter_catalogue(uuid,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.restore_starter_catalogue(uuid,uuid) TO authenticated;

CREATE FUNCTION public.create_parameter_with_matrices(_expected_actor uuid, _expected_lab uuid, _parameter jsonb, _configs jsonb)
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
  IF jsonb_array_length(_configs) NOT BETWEEN 1 AND 11 OR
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
