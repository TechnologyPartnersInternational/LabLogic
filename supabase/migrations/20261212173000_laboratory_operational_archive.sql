-- #42: administrator-only, consistent tenant operational archive.
-- Deliberately excludes authentication secrets, invitation tokens, notifications,
-- arbitrary settings, and binary objects. This is not a database backup.
CREATE FUNCTION public.export_laboratory_records()
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  t text;
  collection jsonb;
  archive jsonb;
  total_bytes bigint := 0;
BEGIN
  IF actor IS NULL OR lab IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.user_roles u
    WHERE u.user_id=actor AND u.organization_id=lab AND u.role='admin'::public.lab_role
  ) THEN
    RAISE EXCEPTION 'Laboratory administrator access required' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_build_object(
    'schema_version',1,'archive_type','laboratory_operational_records',
    'organization_id',lab,'exported_at',statement_timestamp(),'exported_by',actor,
    'organization',to_jsonb(o),
    'coverage',jsonb_build_object(
      'full_database_backup',false,'binary_objects',false,
      'excluded','Authentication records, invitations, notifications, unrecognized lab settings, non-analytical audit payloads, and binary files',
      'limits','10000 rows per collection and 20 MB total; oversized exports fail without truncation')
  ) INTO archive FROM public.organizations o WHERE o.id=lab;
  IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory unavailable' USING ERRCODE='42501'; END IF;

  -- Fixed server-owned allowlist; no client-supplied table or filter.
  FOREACH t IN ARRAY ARRAY['clients','projects','samples','results','departments',
    'parameters','parameter_configs','methods','test_packages','test_package_parameters',
    'calculation_rule_configs','validation_rule_configs','validation_errors',
    'compliance_documents','user_roles','result_calculation_provenance']
  LOOP
    EXECUTE format(
      'SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id), ''[]''::jsonb) FROM
       (SELECT * FROM public.%I WHERE organization_id=$1 ORDER BY id LIMIT 10001) x',t)
      INTO collection USING lab;
    total_bytes := total_bytes + octet_length(collection::text);
    IF jsonb_array_length(collection)>10000 OR total_bytes>20000000 THEN
      RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000';
    END IF;
    archive := archive || jsonb_build_object(t,collection);
  END LOOP;

  -- Explicit projections exclude authentication-related fields and unknown settings.
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb) INTO collection
    FROM (SELECT id,organization_id,full_name,email,created_at,updated_at
          FROM public.profiles WHERE organization_id=lab ORDER BY id LIMIT 10001) x;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive := archive || jsonb_build_object('profiles',collection);

  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb) INTO collection
    FROM (SELECT id,organization_id,setting_key,setting_value,description,created_at,updated_at
          FROM public.lab_settings WHERE organization_id=lab
          AND setting_key IN ('lab_name','lab_short_name','lab_address','lab_phone',
            'lab_email','lab_accreditation','lab_tagline','lab_type')
          ORDER BY id LIMIT 10001) x;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive := archive || jsonb_build_object('lab_settings',collection);

  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.result_id,x.approved_at),'[]'::jsonb) INTO collection
    FROM (SELECT * FROM public.result_approval_snapshots WHERE organization_id=lab
          ORDER BY result_id,approved_at LIMIT 10001) x;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive := archive || jsonb_build_object('approval_snapshots',collection);

  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at,x.id),'[]'::jsonb) INTO collection
    FROM (SELECT id,entity_type,entity_id,action,user_id,actor_source,created_at,previous_value,new_value,reason
          FROM public.audit_logs WHERE organization_id=lab
          AND entity_type IN ('projects','samples','results','parameters','parameter_configs',
              'methods','calculation_rule_configs','validation_rule_configs','user_roles')
          ORDER BY created_at,id LIMIT 10001) x;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive := archive || jsonb_build_object('audit_events',collection);
  IF octet_length(archive::text)>20000000 THEN
    RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000';
  END IF;
  RETURN archive::text;
END;
$$;
REVOKE ALL ON FUNCTION public.export_laboratory_records() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.export_laboratory_records() TO authenticated;
