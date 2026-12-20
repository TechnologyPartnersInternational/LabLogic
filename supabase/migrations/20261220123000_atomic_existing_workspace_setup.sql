-- Restore the existing workspace setup route without re-enabling destructive
-- department replacement. Every requested change commits in one actor-bound
-- transaction; existing departments, staff assignments and analysis history stay.
CREATE FUNCTION public.configure_existing_lab_workspace(
  _expected_actor uuid, _expected_lab uuid, _pack text, _departments jsonb, _settings jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
  start_order integer; setting record; saved_settings jsonb; requested_slugs jsonb; expected_slugs jsonb;
BEGIN
  IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
     OR lab IS DISTINCT FROM _expected_lab OR NOT coalesce(public.is_admin(actor),false) THEN
    RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE='42501';
  END IF;
  IF jsonb_typeof(_departments) IS DISTINCT FROM 'array'
     OR jsonb_typeof(_settings) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Invalid workspace configuration' USING ERRCODE='23514';
  END IF;
  IF jsonb_array_length(_departments) NOT BETWEEN 1 AND 100 OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(_departments) d
    WHERE jsonb_typeof(d) IS DISTINCT FROM 'object'
      OR jsonb_typeof(d->'name') IS DISTINCT FROM 'string'
      OR length(btrim(d->>'name')) NOT BETWEEN 1 AND 200
      OR jsonb_typeof(d->'slug') IS DISTINCT FROM 'string'
      OR d->>'slug' !~ '^[a-z0-9][a-z0-9-]{0,118}[a-z0-9]$'
      OR jsonb_typeof(d->'icon') IS DISTINCT FROM 'string'
      OR length(btrim(d->>'icon')) NOT BETWEEN 1 AND 100
      OR jsonb_typeof(d->'analyte_groups') IS DISTINCT FROM 'array'
  ) OR (SELECT count(DISTINCT d->>'slug') FROM jsonb_array_elements(_departments) d)<>jsonb_array_length(_departments)
  THEN RAISE EXCEPTION 'Invalid starter departments' USING ERRCODE='23514'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(_departments) d
    WHERE jsonb_array_length(d->'analyte_groups') NOT BETWEEN 1 AND 200
      OR EXISTS (SELECT 1 FROM jsonb_array_elements(d->'analyte_groups') g
        WHERE jsonb_typeof(g) IS DISTINCT FROM 'object'
          OR jsonb_typeof(g->'key') IS DISTINCT FROM 'string'
          OR length(btrim(g->>'key')) NOT BETWEEN 1 AND 200
          OR jsonb_typeof(g->'label') IS DISTINCT FROM 'string'
          OR length(btrim(g->>'label')) NOT BETWEEN 1 AND 200)
      OR (SELECT count(DISTINCT g->>'key') FROM jsonb_array_elements(d->'analyte_groups') g)<>jsonb_array_length(d->'analyte_groups')
  ) THEN RAISE EXCEPTION 'Invalid starter analyte groups' USING ERRCODE='23514'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each(_settings) s
    WHERE s.key NOT IN ('lab_tagline','lab_address','lab_phone','lab_email')
       OR jsonb_typeof(s.value) IS DISTINCT FROM 'string'
       OR length(btrim(s.value #>> '{}')) NOT BETWEEN 1 AND 2000)
  THEN RAISE EXCEPTION 'Invalid workspace contact settings' USING ERRCODE='23514'; END IF;
  -- Use exactly the standard section identities consumed by the starter installer.
  -- Reject stale clients sending prefixed custom department slugs, before writes.
  IF NOT EXISTS (SELECT 1 FROM public.starter_packs WHERE id=_pack) THEN
    RAISE EXCEPTION 'Select an available starter pack' USING ERRCODE='23514';
  END IF;
  SELECT jsonb_agg(d->>'slug' ORDER BY d->>'slug') INTO requested_slugs FROM jsonb_array_elements(_departments) d;
  IF _pack='environmental' THEN
    expected_slugs:='["instrumentation","microbiology","wet-chemistry"]'::jsonb;
  ELSE
    SELECT jsonb_agg(section ORDER BY section) INTO expected_slugs FROM (
      SELECT DISTINCT replace(lab_section::text,'_','-') AS section FROM public.industry_starter_profiles WHERE pack_id=_pack
    ) sections;
  END IF;
  IF expected_slugs IS NULL OR requested_slugs IS DISTINCT FROM expected_slugs THEN
    RAISE EXCEPTION 'Starter departments do not match the selected pack' USING ERRCODE='23514';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(lab::text,97));
  SELECT coalesce(max(sort_order),0) INTO start_order FROM public.departments WHERE organization_id=lab;
  INSERT INTO public.departments(name,slug,icon,analyte_groups,sort_order,organization_id,created_by)
  SELECT d->>'name',d->>'slug',d->>'icon',d->'analyte_groups',start_order+n::integer,lab,actor
  FROM jsonb_array_elements(_departments) WITH ORDINALITY AS x(d,n)
  WHERE NOT EXISTS (SELECT 1 FROM public.departments e WHERE e.organization_id=lab AND e.slug=d->>'slug')
  ON CONFLICT DO NOTHING;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(_departments) d
    WHERE NOT EXISTS (SELECT 1 FROM public.departments e WHERE e.organization_id=lab AND e.slug=d->>'slug'))
  THEN RAISE EXCEPTION 'Requested departments could not be confirmed' USING ERRCODE='PT409'; END IF;
  -- Existing installer validates the pack and actor; any failure rolls back the
  -- new departments as well. Install after department creation for identity.
  PERFORM public.install_lab_starter_packs(actor,lab,ARRAY[_pack]);
  -- An existing unmapped legacy parameter can prevent the installer creating
  -- a standard-owned identity. Never reassign historical parameters or return
  -- a success receipt for inaccessible industry references. Roll back instead.
  IF _pack<>'environmental' AND EXISTS (
    SELECT 1 FROM public.industry_starter_profiles sp WHERE sp.pack_id=_pack
    AND NOT EXISTS (SELECT 1 FROM public.parameters p JOIN public.departments d
      ON d.id=p.department_id AND d.organization_id=lab
      WHERE p.organization_id=lab AND p.lab_section=sp.lab_section
        AND lower(btrim(p.name))=lower(btrim(sp.parameter_name))
        AND d.slug=replace(sp.lab_section::text,'_','-'))
  ) THEN RAISE EXCEPTION 'Starter references have unmapped legacy departments; review the catalogue before retrying' USING ERRCODE='23514'; END IF;
  saved_settings:=jsonb_build_object('lab_type',public.save_lab_setting_for_actor(actor,lab,'lab_type',_pack));
  FOR setting IN SELECT key,value FROM jsonb_each_text(_settings) ORDER BY key LOOP
    saved_settings:=saved_settings || jsonb_build_object(setting.key,
      public.save_lab_setting_for_actor(actor,lab,setting.key,setting.value));
  END LOOP;
  RETURN jsonb_build_object('lab_id',lab,'pack',_pack,'department_slugs',requested_slugs,'settings',saved_settings);
END;
$$;
REVOKE ALL ON FUNCTION public.configure_existing_lab_workspace(uuid,uuid,text,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.configure_existing_lab_workspace(uuid,uuid,text,jsonb,jsonb) TO authenticated;

-- Fresh registration must create departments before installing references.
-- #11: commit the new laboratory, founder, starter packs, departments and
-- laboratory type together. Auth signup is intentionally a separate operation;
-- an authenticated founder can resume after a failed registration.
CREATE OR REPLACE FUNCTION public.register_laboratory_workspace(
  _user_id uuid, _org_name text, _org_slug text, _packs text[], _departments jsonb
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE lab uuid; selected_pack text;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM _user_id THEN
    RAISE EXCEPTION 'Register your own laboratory' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM public.profiles WHERE id=_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Account profile is not ready' USING ERRCODE='42501'; END IF;
  IF _org_name IS NULL OR length(btrim(_org_name))<2 OR _org_slug IS NULL
     OR _org_slug !~ '^[a-z0-9][a-z0-9-]{0,46}[a-z0-9]$' THEN
    RAISE EXCEPTION 'Invalid laboratory name or web name' USING ERRCODE='23514';
  END IF;
  IF jsonb_typeof(_departments) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid starter departments' USING ERRCODE='23514';
  END IF;
  IF jsonb_array_length(_departments) NOT BETWEEN 1 AND 100 OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(_departments) d
    WHERE jsonb_typeof(d) IS DISTINCT FROM 'object'
      OR jsonb_typeof(d->'name') IS DISTINCT FROM 'string'
      OR length(btrim(d->>'name')) NOT BETWEEN 1 AND 200
      OR jsonb_typeof(d->'slug') IS DISTINCT FROM 'string'
      OR d->>'slug' !~ '^[a-z0-9][a-z0-9-]{0,118}[a-z0-9]$'
      OR jsonb_typeof(d->'icon') IS DISTINCT FROM 'string'
      OR length(btrim(d->>'icon')) NOT BETWEEN 1 AND 100
      OR jsonb_typeof(d->'analyte_groups') IS DISTINCT FROM 'array'
  ) OR (SELECT count(DISTINCT d->>'slug') FROM jsonb_array_elements(_departments) d)<>jsonb_array_length(_departments)
  THEN RAISE EXCEPTION 'Invalid starter departments' USING ERRCODE='23514'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(_departments) d
    WHERE jsonb_array_length(d->'analyte_groups') NOT BETWEEN 1 AND 200
      OR EXISTS (SELECT 1 FROM jsonb_array_elements(d->'analyte_groups') g
        WHERE jsonb_typeof(g) IS DISTINCT FROM 'object'
          OR jsonb_typeof(g->'key') IS DISTINCT FROM 'string'
          OR length(btrim(g->>'key')) NOT BETWEEN 1 AND 200
          OR jsonb_typeof(g->'label') IS DISTINCT FROM 'string'
          OR length(btrim(g->>'label')) NOT BETWEEN 1 AND 200)
      OR (SELECT count(DISTINCT g->>'key') FROM jsonb_array_elements(d->'analyte_groups') g)<>jsonb_array_length(d->'analyte_groups')
  ) THEN RAISE EXCEPTION 'Invalid starter analyte groups' USING ERRCODE='23514'; END IF;
  -- Retain the existing actor/profile lock and membership guards. Create the
  -- founder and requested department identities before copying any catalogue.
  -- All changes still share this transaction; a duplicate slug or pack failure
  -- leaves no laboratory membership. Existing workspaces are not rewritten.
  IF coalesce(cardinality(_packs),0) NOT BETWEEN 1 AND 20 OR
     (SELECT count(DISTINCT s.id) FROM unnest(_packs) AS x(id)
       JOIN public.starter_packs s ON s.id=x.id)<>cardinality(_packs) THEN
    RAISE EXCEPTION 'Select distinct available starter packs' USING ERRCODE='23514';
  END IF;
  IF EXISTS (SELECT 1 FROM public.profiles WHERE id=_user_id AND organization_id IS NOT NULL)
     OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND organization_id IS NOT NULL) THEN
    RAISE EXCEPTION 'This account already belongs to a laboratory' USING ERRCODE='42501';
  END IF;
  INSERT INTO public.organizations(name,slug,industry_suite,created_by)
    VALUES(btrim(_org_name),_org_slug,_packs[1],_user_id) RETURNING id INTO lab;
  UPDATE public.profiles SET organization_id=lab WHERE id=_user_id;
  INSERT INTO public.user_roles(user_id,role,organization_id) VALUES(_user_id,'admin',lab);
  INSERT INTO public.departments(name,slug,icon,analyte_groups,sort_order,organization_id,created_by)
  SELECT d->>'name',d->>'slug',d->>'icon',d->'analyte_groups',n::integer,lab,_user_id
  FROM jsonb_array_elements(_departments) WITH ORDINALITY AS x(d,n);
  -- Preserve the historical base environmental starter and selected packs,
  -- now resolving their parameter identities to departments that exist.
  PERFORM public.copy_starter_set(lab);
  FOREACH selected_pack IN ARRAY _packs LOOP
    PERFORM public.copy_industry_pack(lab,selected_pack);
  END LOOP;
  INSERT INTO public.lab_settings(setting_key,setting_value,organization_id)
  VALUES('lab_type',_packs[1],lab)
  ON CONFLICT (organization_id,setting_key) DO UPDATE SET setting_value=EXCLUDED.setting_value;
  RETURN lab;
END;
$$;
REVOKE ALL ON FUNCTION public.register_laboratory_workspace(uuid,text,text,text[],jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.register_laboratory_workspace(uuid,text,text,text[],jsonb) TO authenticated;
