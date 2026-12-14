-- #42/#40: complete archive integrity parity with paged archive and retrieval.
-- Existing tenant/admin, size, exact JSON, immutable artifacts and audit filters are preserved.
-- #42: reject oversized binary collections before encoding.
CREATE OR REPLACE FUNCTION public.export_released_project_records(_project_id uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  project_record public.projects%ROWTYPE;
  archive jsonb;
BEGIN
  -- Restrict this bulk, raw-data export to the laboratory's current administrators.
  IF actor IS NULL OR lab IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id=actor AND ur.organization_id=lab AND ur.role='admin'::public.lab_role
  ) THEN
    RAISE EXCEPTION 'Laboratory administrator access required' USING ERRCODE='42501';
  END IF;
  SELECT p.* INTO project_record FROM public.projects p
    WHERE p.id=_project_id AND p.organization_id=lab AND p.status='completed'
      AND (p.released_at IS NOT NULL OR p.results_issued_date IS NOT NULL);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Released laboratory project unavailable' USING ERRCODE='42501';
  END IF;

  IF (SELECT coalesce(sum(octet_length(pdf_bytes)),0) FROM public.issued_certificate_amendments
     WHERE project_id=_project_id AND organization_id=lab)>15000000 THEN
    RAISE EXCEPTION 'Amended certificate PDFs exceed interactive export limit' USING ERRCODE='54000';
  END IF;

  -- Bound binary work before materializing or encoding PDFs.
  IF ((SELECT coalesce(sum(octet_length(pdf_bytes)),0) FROM public.issued_certificates WHERE organization_id=lab AND project_id=_project_id)
     +(SELECT coalesce(sum(octet_length(pdf_bytes)),0) FROM public.issued_certificate_amendments WHERE organization_id=lab AND project_id=_project_id))>15000000
     OR (SELECT count(*) FROM public.issued_certificate_amendments WHERE organization_id=lab AND project_id=_project_id)>10000 THEN
    RAISE EXCEPTION 'Certificate PDFs exceed interactive export limit' USING ERRCODE='54000';
  END IF;

  -- Materialize the scoped identity sets, with bounded result sizes. An oversized
  -- export fails rather than silently returning truncated records.
  WITH sample_rows AS MATERIALIZED (
    SELECT s.* FROM public.samples s WHERE s.project_id=_project_id AND s.organization_id=lab
      ORDER BY s.id LIMIT 10001
  ), result_rows AS MATERIALIZED (
    SELECT r.* FROM public.results r JOIN sample_rows s ON s.id=r.sample_id
      WHERE r.organization_id=lab ORDER BY r.id LIMIT 10001
  ), approval_rows AS (
    SELECT a.* FROM public.result_approval_snapshots a JOIN result_rows r
      ON r.id=a.result_id AND r.sample_id=a.sample_id
      WHERE a.organization_id=lab ORDER BY a.result_id,a.approved_at LIMIT 10001
  ), calculation_rows AS (
    SELECT c.* FROM public.result_calculation_provenance c JOIN result_rows r
      ON r.id=c.result_id AND r.sample_id=c.sample_id
      WHERE c.organization_id=lab ORDER BY c.id LIMIT 10001
  ), audit_rows AS (
    SELECT a.id,a.organization_id,a.entity_type,a.entity_id,a.action,a.user_id,a.actor_source,a.created_at,
           a.previous_value,a.new_value,a.reason
    FROM public.audit_logs a WHERE a.organization_id=lab AND (
      (a.entity_type='projects' AND a.entity_id=_project_id)
      OR (a.entity_type='samples' AND a.entity_id IN (SELECT id FROM sample_rows))
      OR (a.entity_type='results' AND a.entity_id IN (SELECT id FROM result_rows))
    ) ORDER BY a.created_at,a.id LIMIT 10001
  )
  SELECT jsonb_build_object(
    'schema_version',1,'archive_type','released_project_records',
    'exported_at',statement_timestamp(),'exported_by',actor,'organization_id',lab,
    'project',to_jsonb(project_record),
    'coverage',jsonb_build_object(
      'issued_certificate',EXISTS (SELECT 1 FROM public.issued_certificates c WHERE c.project_id=_project_id AND c.organization_id=lab),'full_laboratory_backup',false,
      'audit_scope','retained audit rows for currently retained project, samples and results',
      'approval_metadata','recorded snapshots only; historical gaps are not reconstructed'),
    'issued_certificate',(SELECT (to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64'),'pdf_sha256',encode(sha256(c.pdf_bytes),'hex')) FROM public.issued_certificates c WHERE c.project_id=_project_id AND c.organization_id=lab),
    'certificate_amendments',coalesce((SELECT jsonb_agg((to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64'),'pdf_sha256',encode(sha256(c.pdf_bytes),'hex')) ORDER BY c.version)
       FROM public.issued_certificate_amendments c WHERE c.project_id=_project_id AND c.organization_id=lab),'[]'::jsonb),
    'samples',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.id) FROM sample_rows s),'[]'::jsonb),
    'results',coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM result_rows r),'[]'::jsonb),
    'approval_snapshots',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.result_id,a.approved_at) FROM approval_rows a),'[]'::jsonb),
    'calculation_provenance',coalesce((SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM calculation_rows c),'[]'::jsonb),
    'audit_events',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.created_at,a.id) FROM audit_rows a),'[]'::jsonb)
  ) INTO archive;

  IF jsonb_array_length(archive->'samples')>10000 OR jsonb_array_length(archive->'results')>10000
    OR jsonb_array_length(archive->'approval_snapshots')>10000
    OR jsonb_array_length(archive->'calculation_provenance')>10000
    OR jsonb_array_length(archive->'audit_events')>10000
    OR octet_length(archive::text)>20000000 THEN
    RAISE EXCEPTION 'Archive exceeds interactive export limit; controlled offline export required' USING ERRCODE='54000';
  END IF;
  -- Return text instead of JSON to preserve exact database numeric literals
  -- when a browser downloads the file.
  RETURN archive::text;
END;
$$;
REVOKE ALL ON FUNCTION public.export_released_project_records(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.export_released_project_records(uuid) TO authenticated;

-- Apply the same preflight to the tenant-wide operational archive.
CREATE OR REPLACE FUNCTION public.export_laboratory_records()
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
  -- Reject excess certificate bytes/counts before constructing any operational collection.
  IF ((SELECT coalesce(sum(octet_length(pdf_bytes)),0) FROM public.issued_certificates WHERE organization_id=lab)
     +(SELECT coalesce(sum(octet_length(pdf_bytes)),0) FROM public.issued_certificate_amendments WHERE organization_id=lab))>15000000
     OR (SELECT count(*) FROM public.issued_certificates WHERE organization_id=lab)>10000
     OR (SELECT count(*) FROM public.issued_certificate_amendments WHERE organization_id=lab)>10000 THEN
    RAISE EXCEPTION 'Certificate PDFs exceed interactive export limit' USING ERRCODE='54000';
  END IF;
  SELECT jsonb_build_object(
    'schema_version',1,'archive_type','laboratory_operational_records',
    'organization_id',lab,'exported_at',statement_timestamp(),'exported_by',actor,
    'organization',to_jsonb(o),
    'coverage',jsonb_build_object(
      'full_database_backup',false,'binary_objects',false,'issued_certificate_pdfs',true,
      'excluded','Authentication records, invitations, notifications, unrecognized lab settings, non-analytical audit payloads, and binary files other than issued certificate PDFs',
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
    FROM (SELECT id,organization_id,entity_type,entity_id,action,user_id,actor_source,created_at,previous_value,new_value,reason
          FROM public.audit_logs WHERE organization_id=lab
          AND entity_type IN ('projects','samples','results','parameters','parameter_configs',
              'methods','calculation_rule_configs','validation_rule_configs','user_roles')
          ORDER BY created_at,id LIMIT 10001) x;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive := archive || jsonb_build_object('audit_events',collection);
  SELECT coalesce(jsonb_agg((to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64'),'pdf_sha256',encode(sha256(c.pdf_bytes),'hex')) ORDER BY c.project_id),'[]'::jsonb) INTO collection
    FROM (SELECT * FROM public.issued_certificates WHERE organization_id=lab ORDER BY project_id LIMIT 10001) c;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive:=archive || jsonb_build_object('issued_certificates',collection);
  SELECT coalesce(jsonb_agg((to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64'),'pdf_sha256',encode(sha256(c.pdf_bytes),'hex')) ORDER BY c.project_id,c.version),'[]'::jsonb) INTO collection
    FROM (SELECT * FROM public.issued_certificate_amendments WHERE organization_id=lab ORDER BY project_id,version LIMIT 10001) c;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive:=archive || jsonb_build_object('certificate_amendments',collection);
  IF octet_length(archive::text)>20000000 THEN
    RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000';
  END IF;
  RETURN archive::text;
END;
$$;
REVOKE ALL ON FUNCTION public.export_laboratory_records() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.export_laboratory_records() TO authenticated;
