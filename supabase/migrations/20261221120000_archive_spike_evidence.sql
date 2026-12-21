-- #23/#42: preserve immutable QC assessment history in authorized bounded exports.
-- #34/#41/#42: retain the exact recorded validation evidence and audit events in
-- released-project, laboratory and paged exports. Existing authorization,
-- pagination, byte limits, certificate digests and historical records unchanged.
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
  ), validation_rows AS MATERIALIZED (
    SELECT v.* FROM public.validation_errors v JOIN result_rows r ON r.id=v.result_id
      WHERE v.organization_id=lab ORDER BY v.id LIMIT 10001
  ), spike_rows AS MATERIALIZED (
    SELECT q.* FROM public.qc_spike_assessments q
    JOIN sample_rows s ON s.id=q.sample_id
    JOIN sample_rows n ON n.id=q.native_sample_id
    WHERE q.organization_id=lab ORDER BY q.id LIMIT 10001
  ), audit_rows AS (
    SELECT a.id,a.organization_id,a.entity_type,a.entity_id,a.action,a.user_id,a.actor_source,a.created_at,
           a.previous_value,a.new_value,a.reason
    FROM public.audit_logs a WHERE a.organization_id=lab AND (
      (a.entity_type='projects' AND a.entity_id=_project_id)
      OR (a.entity_type='samples' AND a.entity_id IN (SELECT id FROM sample_rows))
      OR (a.entity_type='results' AND a.entity_id IN (SELECT id FROM result_rows))
      OR (a.entity_type='validation_errors' AND a.entity_id IN (SELECT id FROM validation_rows))
    ) ORDER BY a.created_at,a.id LIMIT 10001
  )
  SELECT jsonb_build_object(
    'schema_version',1,'archive_type','released_project_records',
    'exported_at',statement_timestamp(),'exported_by',actor,'organization_id',lab,
    'project',to_jsonb(project_record),
    'coverage',jsonb_build_object(
      'issued_certificate',EXISTS (SELECT 1 FROM public.issued_certificates c WHERE c.project_id=_project_id AND c.organization_id=lab),'full_laboratory_backup',false,
      'audit_scope','retained audit rows for currently retained project, samples, results and validation flags',
      'approval_metadata','recorded snapshots only; historical gaps are not reconstructed'),
    'issued_certificate',(SELECT (to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64'),'pdf_sha256',encode(sha256(c.pdf_bytes),'hex')) FROM public.issued_certificates c WHERE c.project_id=_project_id AND c.organization_id=lab),
    'certificate_amendments',coalesce((SELECT jsonb_agg((to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64'),'pdf_sha256',encode(sha256(c.pdf_bytes),'hex')) ORDER BY c.version)
       FROM public.issued_certificate_amendments c WHERE c.project_id=_project_id AND c.organization_id=lab),'[]'::jsonb),
    'samples',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.id) FROM sample_rows s),'[]'::jsonb),
    'results',coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM result_rows r),'[]'::jsonb),
    'approval_snapshots',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.result_id,a.approved_at) FROM approval_rows a),'[]'::jsonb),
    'calculation_provenance',coalesce((SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM calculation_rows c),'[]'::jsonb),
    'validation_errors',coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM validation_rows v),'[]'::jsonb),
    'qc_spike_assessments',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q.id) FROM spike_rows q),'[]'::jsonb),
    'audit_events',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.created_at,a.id) FROM audit_rows a),'[]'::jsonb)
  ) INTO archive;

  IF jsonb_array_length(archive->'samples')>10000 OR jsonb_array_length(archive->'results')>10000
    OR jsonb_array_length(archive->'approval_snapshots')>10000
    OR jsonb_array_length(archive->'calculation_provenance')>10000
    OR jsonb_array_length(archive->'validation_errors')>10000
    OR jsonb_array_length(archive->'qc_spike_assessments')>10000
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

-- #42: Preserve the actual matrix depth configuration used for future sample registration.
-- Keep both fixed export allowlists, tenant guards, projections and size bounds.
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
    'compliance_documents','user_roles','result_calculation_provenance','qc_spike_assessments']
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

  -- Registry rows use tenant-scoped text primary keys, not an id column.
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.code COLLATE "C"),'[]'::jsonb) INTO collection
    FROM (SELECT organization_id,code,label FROM public.lab_matrices
          WHERE organization_id=lab ORDER BY code COLLATE "C" LIMIT 10001) x;
  total_bytes := total_bytes + octet_length(collection::text);
  IF jsonb_array_length(collection)>10000 OR total_bytes>20000000 THEN
    RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000';
  END IF;
  archive := archive || jsonb_build_object('lab_matrices',collection);
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.pack_id COLLATE "C"),'[]'::jsonb) INTO collection
    FROM (SELECT organization_id,pack_id,installed_at FROM public.lab_starter_packs
          WHERE organization_id=lab ORDER BY pack_id COLLATE "C" LIMIT 10001) x;
  total_bytes := total_bytes + octet_length(collection::text);
  IF jsonb_array_length(collection)>10000 OR total_bytes>20000000 THEN
    RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000';
  END IF;
  archive := archive || jsonb_build_object('lab_starter_packs',collection);

  -- Explicit projections exclude authentication-related fields and unknown settings.
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb) INTO collection
    FROM (SELECT id,organization_id,full_name,email,created_at,updated_at,deactivated_at,deactivated_by
          FROM public.profiles WHERE organization_id=lab ORDER BY id LIMIT 10001) x;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive := archive || jsonb_build_object('profiles',collection);

  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb) INTO collection
    FROM (SELECT id,organization_id,setting_key,setting_value,description,created_at,updated_at
          FROM public.lab_settings WHERE organization_id=lab
          AND setting_key IN ('lab_name','lab_short_name','lab_address','lab_phone',
            'lab_email','lab_accreditation','lab_tagline','lab_type','lab_manager_name','lab_qa_contact_name','lab_certificate_logo_rgb','matrix_depths')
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
              'methods','calculation_rule_configs','validation_rule_configs','validation_errors','user_roles','staff_access')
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

CREATE OR REPLACE FUNCTION public.export_laboratory_archive_page(
 _expected_actor uuid,_expected_lab uuid,_collection text,
 _after text DEFAULT NULL,_limit integer DEFAULT 100
) RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path='' SET timezone='UTC'
AS $archive$
DECLARE
 actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
 tbl text; k text:='x.id::text'; scope text:='x.organization_id=$1';
 payload text:='to_jsonb(x)-''export_key'''; n integer:=_limit;
 rows jsonb; more boolean; total bigint; answer jsonb;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
 OR lab IS DISTINCT FROM _expected_lab OR NOT EXISTS (
 SELECT 1 FROM public.user_roles u WHERE u.user_id=actor AND u.organization_id=lab
 AND u.role='admin'::public.lab_role) THEN
   RAISE EXCEPTION 'Laboratory administrator access required' USING ERRCODE='42501';
 END IF;
 IF _limit IS NULL OR _limit NOT BETWEEN 1 AND 200 OR
 (_after IS NOT NULL AND length(_after) NOT BETWEEN 1 AND 128) THEN
   RAISE EXCEPTION 'Invalid page request' USING ERRCODE='22023';
 END IF;
 CASE _collection
 WHEN 'clients' THEN tbl:='clients';
 WHEN 'projects' THEN tbl:='projects';
 WHEN 'samples' THEN tbl:='samples';
 WHEN 'results' THEN tbl:='results';
 WHEN 'departments' THEN tbl:='departments';
 WHEN 'parameters' THEN tbl:='parameters';
 WHEN 'parameter_configs' THEN tbl:='parameter_configs';
 WHEN 'methods' THEN tbl:='methods';
 WHEN 'lab_matrices' THEN tbl:='lab_matrices'; k:='x.code';
   payload:='jsonb_build_object(''organization_id'',x.organization_id,''code'',x.code,''label'',x.label)';
 WHEN 'lab_starter_packs' THEN tbl:='lab_starter_packs'; k:='x.pack_id';
   payload:='jsonb_build_object(''organization_id'',x.organization_id,''pack_id'',x.pack_id,''installed_at'',x.installed_at)';
 WHEN 'test_packages' THEN tbl:='test_packages';
 WHEN 'test_package_parameters' THEN tbl:='test_package_parameters';
 WHEN 'calculation_rule_configs' THEN tbl:='calculation_rule_configs';
 WHEN 'validation_rule_configs' THEN tbl:='validation_rule_configs';
 WHEN 'validation_errors' THEN tbl:='validation_errors';
 WHEN 'compliance_documents' THEN tbl:='compliance_documents';
 WHEN 'user_roles' THEN tbl:='user_roles';
 WHEN 'result_calculation_provenance' THEN tbl:='result_calculation_provenance';
 WHEN 'qc_spike_assessments' THEN tbl:='qc_spike_assessments';
 WHEN 'organizations' THEN tbl:='organizations'; scope:='x.id=$1';
 WHEN 'profiles' THEN tbl:='profiles';
   payload:='jsonb_build_object(''id'',x.id,''organization_id'',x.organization_id,''full_name'',x.full_name,''email'',x.email,''created_at'',x.created_at,''updated_at'',x.updated_at,''deactivated_at'',x.deactivated_at,''deactivated_by'',x.deactivated_by)';
 WHEN 'lab_settings' THEN tbl:='lab_settings';
   scope:=scope||' AND x.setting_key IN (''lab_name'',''lab_short_name'',''lab_address'',''lab_phone'',''lab_email'',''lab_accreditation'',''lab_tagline'',''lab_type'',''lab_manager_name'',''lab_qa_contact_name'',''lab_certificate_logo_rgb'',''matrix_depths'')';
   payload:='jsonb_build_object(''id'',x.id,''organization_id'',x.organization_id,''setting_key'',x.setting_key,''setting_value'',x.setting_value,''description'',x.description,''created_at'',x.created_at,''updated_at'',x.updated_at)';
 WHEN 'approval_snapshots' THEN tbl:='result_approval_snapshots'; k:='x.result_id::text||''/''||x.approved_at::text';
 WHEN 'audit_events' THEN tbl:='audit_logs';
   scope:=scope||' AND x.entity_type IN (''projects'',''samples'',''results'',''parameters'',''parameter_configs'',''methods'',''calculation_rule_configs'',''validation_rule_configs'',''validation_errors'',''user_roles'',''staff_access'')';
   payload:='jsonb_build_object(''id'',x.id,''organization_id'',x.organization_id,''entity_type'',x.entity_type,''entity_id'',x.entity_id,''action'',x.action,''user_id'',x.user_id,''actor_source'',x.actor_source,''created_at'',x.created_at,''previous_value'',x.previous_value,''new_value'',x.new_value,''reason'',x.reason)';
 WHEN 'issued_certificates' THEN tbl:='issued_certificates'; k:='x.project_id::text'; n:=1;
   payload:='(to_jsonb(x)-''export_key''-''pdf_bytes'')||jsonb_build_object(''pdf_base64'',encode(x.pdf_bytes,''base64''),''pdf_sha256'',encode(pg_catalog.sha256(x.pdf_bytes),''hex''))';
 WHEN 'certificate_amendments' THEN tbl:='issued_certificate_amendments'; k:='x.project_id::text||''/''||lpad(x.version::text,4,''0'')'; n:=1;
   payload:='(to_jsonb(x)-''export_key''-''pdf_bytes'')||jsonb_build_object(''pdf_base64'',encode(x.pdf_bytes,''base64''),''pdf_sha256'',encode(pg_catalog.sha256(x.pdf_bytes),''hex''))';
 ELSE RAISE EXCEPTION 'Unknown archive collection' USING ERRCODE='22023';
 END CASE;
 -- The table, expressions and projection above are fixed server choices.
 -- Look ahead by identity, not by encoding a second certificate.
 EXECUTE format(
 'WITH keys AS MATERIALIZED (
 SELECT (%s) COLLATE "C" AS export_key FROM public.%I x
 WHERE %s AND ($2 IS NULL OR (%s) COLLATE "C" > $2 COLLATE "C")
 ORDER BY export_key LIMIT ($3+1)
 ), chosen AS MATERIALIZED (SELECT export_key FROM keys ORDER BY export_key LIMIT $3),
 data AS (SELECT x.*,c.export_key FROM public.%I x JOIN chosen c ON (%s) COLLATE "C"=c.export_key WHERE %s)
 SELECT coalesce(jsonb_agg(jsonb_build_object(''key'',x.export_key,''record'',%s) ORDER BY x.export_key),''[]''::jsonb),
 (SELECT count(*) FROM keys)>$3,(SELECT count(*) FROM public.%I x WHERE %s) FROM data x',
 k,tbl,scope,k,tbl,k,scope,payload,tbl,scope)
 INTO rows,more,total USING lab,_after,n;
 IF jsonb_array_length(rows)>n OR (more AND jsonb_array_length(rows)<>n) THEN
 RAISE EXCEPTION 'Ambiguous archive page' USING ERRCODE='23514'; END IF;
 answer:=jsonb_build_object('schema_version',1,'archive_type','laboratory_operational_page',
 'organization_id',lab,'exported_by',actor,'exported_at',statement_timestamp(),
 'collection',_collection,'after',_after,'page_size',n,'total_count',total,
 'has_more',more,'next_cursor',CASE WHEN more THEN rows->(jsonb_array_length(rows)-1)->>'key' END,
 'records',rows,'coverage',jsonb_build_object('full_database_backup',false,'cross_page_snapshot',false,
 'excluded','Authentication records, invitations, notifications, unrecognized settings, non-analytical audit and binary objects other than issued certificates'));
 IF octet_length(answer::text)>20000000 THEN
 RAISE EXCEPTION 'Archive page too large; reduce page size or arrange controlled offline export' USING ERRCODE='54000'; END IF;
 RETURN answer::text;
END;
$archive$;
REVOKE ALL ON FUNCTION public.export_laboratory_archive_page(uuid,uuid,text,text,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.export_laboratory_archive_page(uuid,uuid,text,text,integer) TO authenticated;

