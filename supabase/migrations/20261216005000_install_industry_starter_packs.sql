-- Restore missing catalogue rows only after an explicit laboratory-admin request.
CREATE OR REPLACE FUNCTION public.copy_starter_catalogue(_org_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE methods_added integer; parameters_added integer; configs_added integer;
BEGIN
  IF _org_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.organizations WHERE id = _org_id) THEN
    RAISE EXCEPTION 'A laboratory is required' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(_org_id::text, 97));
  INSERT INTO public.lab_matrices(organization_id,code,label)
  SELECT _org_id,code,label FROM public.starter_pack_matrices WHERE pack_id='environmental' ON CONFLICT DO NOTHING;
  INSERT INTO public.lab_matrices VALUES(_org_id,'water','Water (legacy)') ON CONFLICT DO NOTHING;
  INSERT INTO public.lab_starter_packs(organization_id,pack_id) VALUES(_org_id,'environmental') ON CONFLICT DO NOTHING;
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
  IF jsonb_array_length(_configs) NOT BETWEEN 1 AND 100 OR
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


DROP FUNCTION public.configure_starter_matrix_tests(uuid,uuid,public.matrix_type,jsonb);
CREATE FUNCTION public.configure_starter_matrix_tests(_expected_actor uuid, _expected_lab uuid, _matrix text, _configs jsonb)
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
      SELECT 1 FROM public.parameters p
      WHERE p.id=c.parameter_id AND p.organization_id=lab AND (
        EXISTS (SELECT 1 FROM public.starter_matrix_profiles sp WHERE sp.matrix=_matrix AND lower(btrim(sp.parameter_name))=lower(btrim(p.name)) AND sp.lab_section=p.lab_section)
        OR EXISTS (SELECT 1 FROM public.industry_starter_profiles sp JOIN public.lab_starter_packs ins ON ins.pack_id=sp.pack_id AND ins.organization_id=lab
          WHERE sp.matrix=_matrix AND lower(btrim(sp.parameter_name))=lower(btrim(p.name)) AND sp.lab_section=p.lab_section AND sp.result_type=p.result_type)
      )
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
REVOKE ALL ON FUNCTION public.configure_starter_matrix_tests(uuid,uuid,text,jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.configure_starter_matrix_tests(uuid,uuid,text,jsonb) TO authenticated;

CREATE FUNCTION public.copy_industry_pack(_org_id uuid,_pack_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE methods_added int; params_added int; matrices_added int; old_matrix_count int; result jsonb;
BEGIN
 IF _org_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.organizations WHERE id=_org_id) OR
   NOT EXISTS(SELECT 1 FROM public.starter_packs WHERE id=_pack_id) THEN
  RAISE EXCEPTION 'Valid laboratory and starter pack required' USING ERRCODE='23514';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(_org_id::text,97));
 IF _pack_id='environmental' THEN
  SELECT count(*) INTO old_matrix_count FROM public.lab_matrices WHERE organization_id=_org_id;
  result:=public.copy_starter_catalogue(_org_id);
  SELECT count(*)-old_matrix_count INTO matrices_added FROM public.lab_matrices WHERE organization_id=_org_id;
  INSERT INTO public.validation_rule_configs(rule_id,rule_name,category,description,enabled,thresholds,organization_id)
  SELECT rule_id,rule_name,category,description,enabled,thresholds,_org_id FROM public.validation_rule_configs
  WHERE organization_id IS NULL ON CONFLICT(organization_id,rule_id) DO NOTHING;
  RETURN result || jsonb_build_object('matrices',matrices_added);
 END IF;
 INSERT INTO public.lab_matrices(organization_id,code,label)
 SELECT _org_id,code,label FROM public.starter_pack_matrices WHERE pack_id=_pack_id ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS matrices_added=ROW_COUNT;
 INSERT INTO public.methods(code,name,organization,description,organization_id)
 SELECT DISTINCT ON (p.method_code) p.method_code,p.method_name,p.method_organization,p.method_description,_org_id
 FROM public.industry_starter_profiles p WHERE p.pack_id=_pack_id
 ORDER BY p.method_code,p.matrix,p.parameter_name
 ON CONFLICT (organization_id,code) DO NOTHING;
 GET DIAGNOSTICS methods_added=ROW_COUNT;
 INSERT INTO public.parameters(name,abbreviation,lab_section,analyte_group,result_type,organization_id)
 SELECT DISTINCT ON (lower(btrim(p.parameter_name)),p.lab_section)
   p.parameter_name,p.abbreviation,p.lab_section,p.analyte_group,p.result_type,_org_id
 FROM public.industry_starter_profiles p
 WHERE p.pack_id=_pack_id AND NOT EXISTS(
  SELECT 1 FROM public.parameters lp WHERE lp.organization_id=_org_id
   AND lower(btrim(lp.name))=lower(btrim(p.parameter_name)) AND lp.lab_section=p.lab_section
 )
 ORDER BY lower(btrim(p.parameter_name)),p.lab_section,p.matrix;
 GET DIAGNOSTICS params_added=ROW_COUNT;
 INSERT INTO public.lab_starter_packs(organization_id,pack_id) VALUES(_org_id,_pack_id) ON CONFLICT DO NOTHING;
 RETURN jsonb_build_object('matrices',matrices_added,'methods',methods_added,'parameters',params_added,'configurations',0);
END;
$$;
REVOKE ALL ON FUNCTION public.copy_industry_pack(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.copy_starter_set(_org_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE pack_id text;
BEGIN
 SELECT coalesce(industry_suite,'environmental') INTO pack_id FROM public.organizations WHERE id=_org_id;
 IF NOT EXISTS(SELECT 1 FROM public.starter_packs WHERE id=pack_id) THEN pack_id:='environmental'; END IF;
 PERFORM public.copy_industry_pack(_org_id,pack_id);
END;
$$;
REVOKE ALL ON FUNCTION public.copy_starter_set(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.copy_starter_set(uuid) TO service_role;

CREATE FUNCTION public.install_lab_starter_packs(_expected_actor uuid,_expected_lab uuid,_packs text[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); selected_pack text; result jsonb;
  m int:=0; p int:=0; c int:=0; mx int:=0;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor),false) THEN RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE='42501'; END IF;
 IF coalesce(cardinality(_packs),0) NOT BETWEEN 1 AND 20 OR
  (SELECT count(DISTINCT s.id) FROM unnest(_packs) AS x(id) JOIN public.starter_packs s ON s.id=x.id)<>cardinality(_packs) THEN
   RAISE EXCEPTION 'Select distinct available starter packs' USING ERRCODE='23514';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(lab::text,97));
 FOREACH selected_pack IN ARRAY _packs LOOP
  result:=public.copy_industry_pack(lab,selected_pack);
  m:=m+coalesce((result->>'methods')::int,0); p:=p+coalesce((result->>'parameters')::int,0);
  c:=c+coalesce((result->>'configurations')::int,0); mx:=mx+coalesce((result->>'matrices')::int,0);
 END LOOP;
 RETURN jsonb_build_object('methods',m,'parameters',p,'configurations',c,'matrices',mx);
END;
$$;
REVOKE ALL ON FUNCTION public.install_lab_starter_packs(uuid,uuid,text[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.install_lab_starter_packs(uuid,uuid,text[]) TO authenticated;

CREATE FUNCTION public.register_organization_with_packs(_user_id uuid,_org_name text,_org_slug text,_packs text[])
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE lab uuid; selected_pack text;
BEGIN
 IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM _user_id THEN RAISE EXCEPTION 'Register your own laboratory' USING ERRCODE='42501'; END IF;
 IF coalesce(cardinality(_packs),0) NOT BETWEEN 1 AND 20 OR
  (SELECT count(DISTINCT s.id) FROM unnest(_packs) AS x(id) JOIN public.starter_packs s ON s.id=x.id)<>cardinality(_packs) THEN
  RAISE EXCEPTION 'Select distinct available starter packs' USING ERRCODE='23514';
 END IF;
 lab:=public.register_organization(_user_id,_org_name,_org_slug,NULL,_packs[1],NULL);
 FOREACH selected_pack IN ARRAY _packs LOOP
  PERFORM public.copy_industry_pack(lab,selected_pack);
 END LOOP;
 RETURN lab;
END;
$$;
REVOKE ALL ON FUNCTION public.register_organization_with_packs(uuid,text,text,text[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.register_organization_with_packs(uuid,text,text,text[]) TO authenticated;

CREATE FUNCTION public.get_lab_matrix_catalogue(_expected_actor uuid,_expected_lab uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' AS $$
DECLARE lab uuid:=public.get_my_org_id();
BEGIN
 IF auth.uid() IS NULL OR lab IS NULL OR auth.uid() IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
 THEN RAISE EXCEPTION 'Laboratory access required' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object(
  'matrices',coalesce((SELECT jsonb_agg(jsonb_build_object('value',m.code,'label',m.label) ORDER BY m.label) FROM public.lab_matrices m WHERE m.organization_id=lab AND m.code<>'water'),'[]'::jsonb),
  'packs',coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'description',s.description,
    'matrixCount',(SELECT count(*) FROM public.starter_pack_matrices m WHERE m.pack_id=s.id),
    'profileCount',CASE WHEN s.id='environmental' THEN (SELECT count(*) FROM public.starter_matrix_profiles) ELSE (SELECT count(*) FROM public.industry_starter_profiles p WHERE p.pack_id=s.id) END,
    'installed',EXISTS(SELECT 1 FROM public.lab_starter_packs i WHERE i.organization_id=lab AND i.pack_id=s.id)) ORDER BY s.id)
    FROM public.starter_packs s),'[]'::jsonb),
  'profiles',coalesce((SELECT jsonb_agg(jsonb_build_object('matrix',r.matrix,'parameterName',r.parameter_name,'labSection',r.lab_section,'methodCode',r.method_code,'unit',r.reporting_unit,'basis',r.reporting_basis,'resultType',r.result_type))
   FROM (
    SELECT e.matrix,e.parameter_name,e.lab_section,e.method_code,e.reporting_unit,e.reporting_basis,coalesce((SELECT p.result_type FROM public.parameters p WHERE p.organization_id=lab AND lower(btrim(p.name))=lower(btrim(e.parameter_name)) AND p.lab_section=e.lab_section ORDER BY p.created_at,p.id LIMIT 1),'numeric'::public.result_type) AS result_type
    FROM public.starter_matrix_profiles e JOIN public.lab_matrices lm ON lm.organization_id=lab AND lm.code=e.matrix
    UNION ALL
    SELECT p.matrix,p.parameter_name,p.lab_section,p.method_code,p.reporting_unit,p.reporting_basis,p.result_type
    FROM public.industry_starter_profiles p JOIN public.lab_starter_packs ins ON ins.organization_id=lab AND ins.pack_id=p.pack_id
    JOIN public.lab_matrices lm ON lm.organization_id=lab AND lm.code=p.matrix
   ) r),'[]'::jsonb)
 );
END;
$$;
REVOKE ALL ON FUNCTION public.get_lab_matrix_catalogue(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_lab_matrix_catalogue(uuid,uuid) TO authenticated;
