-- #11: commit the new laboratory, founder, starter packs, departments and
-- laboratory type together. Auth signup is intentionally a separate operation;
-- an authenticated founder can resume after a failed registration.
CREATE FUNCTION public.register_laboratory_workspace(
  _user_id uuid, _org_name text, _org_slug text, _packs text[], _departments jsonb
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE lab uuid;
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
  -- The existing RPC validates the pack identifiers, binds the actor, rejects
  -- existing memberships and uses the unique laboratory slug constraint.
  lab:=public.register_organization_with_packs(_user_id,btrim(_org_name),_org_slug,_packs);
  INSERT INTO public.departments(name,slug,icon,analyte_groups,sort_order,organization_id,created_by)
  SELECT d->>'name',d->>'slug',d->>'icon',d->'analyte_groups',n::integer,lab,_user_id
  FROM jsonb_array_elements(_departments) WITH ORDINALITY AS x(d,n);
  INSERT INTO public.lab_settings(setting_key,setting_value,organization_id)
  VALUES('lab_type',_packs[1],lab)
  ON CONFLICT (organization_id,setting_key) DO UPDATE SET setting_value=EXCLUDED.setting_value;
  RETURN lab;
END;
$$;
REVOKE ALL ON FUNCTION public.register_laboratory_workspace(uuid,text,text,text[],jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.register_laboratory_workspace(uuid,text,text,text[],jsonb) TO authenticated;
