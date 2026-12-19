-- CFG-05: add new, distinct matrix tests to an existing tenant parameter atomically.
CREATE FUNCTION public.configure_parameter_matrices(_expected_actor uuid,_expected_lab uuid,_parameter_id uuid,_configs jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); c public.parameter_configs%ROWTYPE; item jsonb; added integer:=0;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
    OR NOT coalesce(public.is_admin(actor),false) THEN
   RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(_configs) IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Matrix configurations required' USING ERRCODE='22023';
 END IF;
 IF jsonb_array_length(_configs) NOT BETWEEN 1 AND 100 OR
    (SELECT count(DISTINCT value->>'matrix') FROM jsonb_array_elements(_configs))<>jsonb_array_length(_configs) THEN
   RAISE EXCEPTION 'Select distinct matrices' USING ERRCODE='23514';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(lab::text,97));
 IF NOT EXISTS(SELECT 1 FROM public.parameters p WHERE p.id=_parameter_id AND p.organization_id=lab) THEN
   RAISE EXCEPTION 'Laboratory parameter required' USING ERRCODE='23514';
 END IF;
 FOR item IN SELECT value FROM jsonb_array_elements(_configs) LOOP
   SELECT * INTO c FROM jsonb_populate_record(NULL::public.parameter_configs,item);
   IF c.matrix IS NULL OR c.matrix='water' OR NOT EXISTS(
     SELECT 1 FROM public.lab_matrices m WHERE m.organization_id=lab AND m.code=c.matrix
   ) OR NOT EXISTS(
     SELECT 1 FROM public.methods m WHERE m.id=c.method_id AND m.organization_id=lab AND coalesce(m.description,'') NOT LIKE 'Setup reference only.%'
   ) OR EXISTS(
     SELECT 1 FROM public.parameter_configs e WHERE e.organization_id=lab AND e.parameter_id=_parameter_id AND e.matrix=c.matrix
   ) OR nullif(btrim(c.canonical_unit),'') IS NULL OR c.mdl IS NULL OR c.loq IS NULL OR c.mdl<0 OR c.loq<c.mdl
     OR c.decimal_places IS NULL OR c.decimal_places NOT BETWEEN 0 AND 10
     OR (c.min_value IS NOT NULL AND c.max_value IS NOT NULL AND c.min_value>c.max_value)
     OR c.report_below_mdl_as IS NULL OR c.report_below_mdl_as NOT IN ('<MDL','ND','value') THEN
     RAISE EXCEPTION 'Use unconfigured registered matrices, laboratory methods, reporting units and explicit valid limits' USING ERRCODE='23514';
   END IF;
   INSERT INTO public.parameter_configs(parameter_id,matrix,method_id,canonical_unit,mdl,loq,min_value,max_value,decimal_places,report_below_mdl_as,organization_id)
   VALUES(_parameter_id,c.matrix,c.method_id,btrim(c.canonical_unit),c.mdl,c.loq,c.min_value,c.max_value,c.decimal_places,c.report_below_mdl_as,lab);
   added:=added+1;
 END LOOP;
 RETURN added;
END;
$$;
REVOKE ALL ON FUNCTION public.configure_parameter_matrices(uuid,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.configure_parameter_matrices(uuid,uuid,uuid,jsonb) TO authenticated;
