-- #13 CFG-03. Department IDs, not a legacy three-value section enum,
-- identify new custom parameters. Existing records are not migrated.
CREATE OR REPLACE FUNCTION public.create_parameter_with_matrices(_expected_actor uuid, _expected_lab uuid, _parameter jsonb, _configs jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE actor uuid := auth.uid(); lab uuid := public.get_my_org_id();
  p public.parameters%ROWTYPE; c public.parameter_configs%ROWTYPE; item jsonb; new_id uuid; department_slug text;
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
  -- The old client can omit department_id. Preserve its existing behavior,
  -- but never discard an explicit department or infer access from its enum.
  IF p.department_id IS NOT NULL THEN
    SELECT d.slug INTO department_slug FROM public.departments d
      WHERE d.id=p.department_id AND d.organization_id=lab AND d.is_active FOR SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Choose an active department in this laboratory' USING ERRCODE='23514';
    END IF;
    p.lab_section := CASE department_slug WHEN 'instrumentation' THEN 'instrumentation'::public.lab_section
      WHEN 'microbiology' THEN 'microbiology'::public.lab_section ELSE 'wet_chemistry'::public.lab_section END;
  END IF;
  IF EXISTS (SELECT 1 FROM public.parameters e WHERE e.organization_id=lab
             AND (CASE WHEN p.department_id IS NULL THEN e.lab_section=p.lab_section
                  ELSE e.department_id=p.department_id OR (e.department_id IS NULL
                    AND department_slug IN ('wet-chemistry','instrumentation','microbiology')
                    AND e.lab_section=p.lab_section) END)
             AND lower(btrim(e.name))=lower(btrim(p.name))) THEN
    RAISE EXCEPTION 'Parameter already exists; configure its matrix from the library' USING ERRCODE = '23505';
  END IF;
  INSERT INTO public.parameters (name,abbreviation,lab_section,analyte_group,result_type,cas_number,organization_id,department_id)
  VALUES (btrim(p.name),btrim(p.abbreviation),p.lab_section,btrim(p.analyte_group),p.result_type,nullif(btrim(p.cas_number),''),lab,p.department_id)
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

-- Guard the direct PostgREST path as well as the atomic catalogue RPC.
-- Do not allow an edit to move an analytical parameter (and every reference
-- to it) between departments, or to change its legacy access identity.
-- Offline fixture/restore and migration writes retain existing behavior.
CREATE FUNCTION public.guard_parameter_department_identity()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL AND auth.role() IS NULL THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN
   IF ROW(NEW.department_id,NEW.lab_section,NEW.organization_id) IS DISTINCT FROM
      ROW(OLD.department_id,OLD.lab_section,OLD.organization_id) THEN
     RAISE EXCEPTION 'Create a new parameter rather than changing its department identity' USING ERRCODE='23514';
   END IF;
   RETURN NEW;
 END IF;
 IF NEW.department_id IS NOT NULL THEN
   PERFORM 1 FROM public.departments d WHERE d.id=NEW.department_id
     AND d.organization_id=NEW.organization_id AND d.is_active FOR SHARE;
   IF NOT FOUND THEN
     RAISE EXCEPTION 'Choose an active department in this laboratory' USING ERRCODE='23514';
   END IF;
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_parameter_department_identity() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_parameter_department_identity BEFORE INSERT OR UPDATE OF department_id,lab_section,organization_id
 ON public.parameters FOR EACH ROW EXECUTE FUNCTION public.guard_parameter_department_identity();
