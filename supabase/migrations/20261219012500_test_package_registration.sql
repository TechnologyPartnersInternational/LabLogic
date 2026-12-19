-- #18 CFG-19: packages are reusable selections, not approvals or result templates.
-- Resolve every member to a unique current matrix configuration; never pick an
-- arbitrary method for a legacy duplicate or silently drop an invalid member.
CREATE FUNCTION public.resolve_test_package_for_actor(
 _expected_actor uuid,_expected_lab uuid,_package_id uuid,_matrix text
) RETURNS uuid[] LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
 pkg public.test_packages%ROWTYPE; members integer; ids uuid[];
 matched integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Laboratory registration role required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO pkg FROM public.test_packages p WHERE p.id=_package_id AND p.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Package unavailable in this laboratory' USING ERRCODE='42501'; END IF;
 IF _matrix IS NULL OR NOT coalesce(_matrix=ANY(pkg.matrices),false)
    OR NOT EXISTS (SELECT 1 FROM public.lab_matrices m WHERE m.organization_id=lab AND m.code=_matrix)
    OR NOT EXISTS (SELECT 1 FROM public.departments d WHERE d.id=pkg.department_id AND d.organization_id=lab AND d.is_active) THEN
   RAISE EXCEPTION 'Choose a registered package matrix and active department' USING ERRCODE='23514';
 END IF;
 SELECT count(*) INTO members FROM public.test_package_parameters pp WHERE pp.test_package_id=pkg.id;
 IF members NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'Package has no valid test membership' USING ERRCODE='23514';
 END IF;
 SELECT array_agg(c.id ORDER BY c.id),count(DISTINCT pp.id)
 INTO ids,matched
 FROM public.test_package_parameters pp
 JOIN public.parameters p ON p.id=pp.parameter_id AND p.organization_id=lab AND p.department_id=pkg.department_id
 JOIN public.parameter_configs c ON c.parameter_id=p.id AND c.organization_id=lab AND c.matrix=_matrix
 JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab AND coalesce(m.description,'') NOT LIKE 'Setup reference only.%'
 WHERE pp.test_package_id=pkg.id AND pp.organization_id=lab;
 IF matched<>members OR coalesce(cardinality(ids),0)<>members OR
    (SELECT count(DISTINCT i) FROM unnest(ids) i)<>members THEN
   RAISE EXCEPTION 'Package has missing, ambiguous or inconsistent matrix tests; review the catalogue before applying' USING ERRCODE='23514';
 END IF;
 RETURN ids;
END;
$$;
REVOKE ALL ON FUNCTION public.resolve_test_package_for_actor(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.resolve_test_package_for_actor(uuid,uuid,uuid,text) TO authenticated;

CREATE FUNCTION public.create_test_package_for_actor(
 _expected_actor uuid,_expected_lab uuid,_name text,_department_id uuid,_matrix text,_config_ids uuid[]
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
 package_id uuid; parameter_ids uuid[]; sections public.lab_section[]; chosen uuid[];
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
    OR NOT coalesce(public.is_admin(actor),false) THEN
   RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE='42501';
 END IF;
 IF _name IS NULL OR length(btrim(_name)) NOT BETWEEN 1 AND 120
   OR coalesce(cardinality(_config_ids),0) NOT BETWEEN 1 AND 500
   OR (SELECT count(DISTINCT i) FROM unnest(_config_ids) i)<>cardinality(_config_ids) THEN
   RAISE EXCEPTION 'Name and unique test selections required' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.departments d WHERE d.id=_department_id AND d.organization_id=lab AND d.is_active)
   OR NOT EXISTS (SELECT 1 FROM public.lab_matrices m WHERE m.organization_id=lab AND m.code=_matrix) THEN
   RAISE EXCEPTION 'Choose a registered matrix and active laboratory department' USING ERRCODE='23514';
 END IF;
 SELECT array_agg(p.id ORDER BY p.id),array_agg(DISTINCT p.lab_section),array_agg(c.id ORDER BY c.id)
 INTO parameter_ids,sections,chosen
 FROM public.parameter_configs c
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab AND p.department_id=_department_id
 JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab AND coalesce(m.description,'') NOT LIKE 'Setup reference only.%'
 WHERE c.organization_id=lab AND c.matrix=_matrix AND c.id=ANY(_config_ids);
 IF coalesce(cardinality(chosen),0)<>cardinality(_config_ids)
   OR (SELECT count(DISTINCT i) FROM unnest(parameter_ids) i)<>cardinality(chosen)
   OR cardinality(sections)<>1 THEN
   RAISE EXCEPTION 'Select unique configured parameters within one department, matrix and analytical section' USING ERRCODE='23514';
 END IF;
 INSERT INTO public.test_packages(name,department_id,lab_section,matrices,organization_id)
 VALUES(btrim(_name),_department_id,sections[1],ARRAY[_matrix],lab) RETURNING id INTO package_id;
 INSERT INTO public.test_package_parameters(test_package_id,parameter_id,organization_id)
 SELECT package_id,p,lab FROM unnest(parameter_ids) p;
 -- A duplicate/missing configuration rolls back both parent and membership.
 IF public.resolve_test_package_for_actor(actor,lab,package_id,_matrix) IS DISTINCT FROM chosen THEN
   RAISE EXCEPTION 'Catalogue changed; review package selections' USING ERRCODE='23514';
 END IF;
 RETURN package_id;
END;
$$;
REVOKE ALL ON FUNCTION public.create_test_package_for_actor(uuid,uuid,text,uuid,text,uuid[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.create_test_package_for_actor(uuid,uuid,text,uuid,text,uuid[]) TO authenticated;
