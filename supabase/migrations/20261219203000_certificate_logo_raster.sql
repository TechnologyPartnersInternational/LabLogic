-- #20: Certificate-specific branding is fixed-size raw RGB, never a URL,
-- SVG, compressed image or executable document. 240 x 120 x 3 bytes = 115200
-- base64 characters without padding. Empty explicitly removes future branding.
-- Keep the original logo in its immutable issuance manifest and amendments.
ALTER TABLE public.lab_settings ADD CONSTRAINT certificate_logo_rgb_representation
 CHECK (setting_key <> 'lab_certificate_logo_rgb' OR
   (setting_value IS NOT NULL AND (setting_value='' OR
     (octet_length(setting_value)=115200 AND setting_value !~ '[^A-Za-z0-9+/]'))));

CREATE OR REPLACE FUNCTION public.save_lab_setting_for_actor(
  _expected_actor uuid, _expected_lab uuid, _key text, _value text
) RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $$
DECLARE saved text;
BEGIN
 IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM _expected_actor
    OR _expected_lab IS NULL OR public.get_my_org_id() IS DISTINCT FROM _expected_lab
    OR NOT coalesce(public.is_admin(auth.uid()),false) THEN
   RAISE EXCEPTION 'Current laboratory administrator required' USING ERRCODE='42501';
 END IF;
 IF _key IS NULL OR _key NOT IN ('lab_name','lab_short_name','lab_address','lab_phone','lab_email',
     'lab_accreditation','lab_tagline','lab_type','lab_manager_name','lab_qa_contact_name','lab_certificate_logo_rgb')
    OR _value IS NULL
    OR (_key<>'lab_certificate_logo_rgb' AND length(_value)>2000)
    OR (_key='lab_certificate_logo_rgb' AND _value<>'' AND
       (octet_length(_value)<>115200 OR _value ~ '[^A-Za-z0-9+/]')) OR (_key='lab_name' AND btrim(_value)='') THEN
   RAISE EXCEPTION 'Invalid laboratory setting' USING ERRCODE='23514';
 END IF;
 saved:=btrim(_value);
 IF _key='lab_name' THEN
   UPDATE public.organizations SET name=saved WHERE id=_expected_lab;
   IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory unavailable' USING ERRCODE='42501'; END IF;
 ELSIF _key='lab_accreditation' THEN
   UPDATE public.organizations SET accreditation=saved WHERE id=_expected_lab;
   IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 INSERT INTO public.lab_settings(organization_id,setting_key,setting_value)
 VALUES(_expected_lab,_key,saved)
 ON CONFLICT (organization_id,setting_key) DO UPDATE SET setting_value=EXCLUDED.setting_value;
 RETURN saved;
END;
$$;
REVOKE ALL ON FUNCTION public.save_lab_setting_for_actor(uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.save_lab_setting_for_actor(uuid,uuid,text,text) TO authenticated;

-- Preserve the existing analytical manifest and version logic. These contact
-- fields are captured on issuance, not fetched when old certificates are read.
-- #39/#40: retain recorded per-container condition and preservation in new issued certificates.
-- Version 2 changes only new originals. Existing version-1 and legacy manifests keep their exact row shape for scope-only amendments.
CREATE OR REPLACE FUNCTION public.certificate_source(_actor uuid,_project_id uuid,_include_calculated boolean)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 lab uuid;
 issuer text;
 p public.projects%ROWTYPE;
 manifest jsonb;
 result_count bigint;
 metadata_version jsonb;
 logo_rgb text;
BEGIN
 SELECT pr.organization_id,nullif(btrim(pr.full_name),'') INTO lab,issuer
 FROM public.profiles pr WHERE pr.id=_actor;
 IF lab IS NULL OR issuer IS NULL OR NOT EXISTS (
   SELECT 1 FROM public.user_roles u WHERE u.user_id=_actor AND u.organization_id=lab AND u.role='qa_officer'
 ) THEN RAISE EXCEPTION 'Named laboratory QA officer required' USING ERRCODE='42501'; END IF;
 IF _include_calculated IS NULL THEN
   RAISE EXCEPTION 'Explicit calculated result inclusion decision required' USING ERRCODE='23514';
 END IF;
 SELECT * INTO p FROM public.projects WHERE id=_project_id AND organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project unavailable' USING ERRCODE='42501'; END IF;
 IF p.status<>'completed' OR p.results_issued_date IS NULL OR p.released_at IS NULL
    OR p.released_by IS NULL OR nullif(btrim(p.released_by_name),'') IS NULL THEN
   RAISE EXCEPTION 'Verified release required before issuance' USING ERRCODE='23514';
 END IF;
 SELECT count(*) INTO result_count FROM public.results r JOIN public.samples s ON s.id=r.sample_id
 WHERE s.project_id=p.id;
 IF result_count=0 OR result_count>2000 THEN
   RAISE EXCEPTION 'Certificate result count outside supported range' USING ERRCODE='54000';
 END IF;
 IF EXISTS (
   SELECT 1 FROM public.samples s WHERE s.project_id=p.id AND
     (s.organization_id IS DISTINCT FROM lab OR s.status<>'released' OR NOT EXISTS (
       SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND (_include_calculated OR r.is_calculated IS NOT TRUE)
     ))
 ) OR EXISTS (
   SELECT 1 FROM public.results r JOIN public.samples s ON s.id=r.sample_id
   LEFT JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.approved_at=r.approved_at
       AND a.approved_by=r.approved_by AND a.organization_id=lab AND a.sample_id=s.id
   WHERE s.project_id=p.id AND (
      r.organization_id IS DISTINCT FROM lab OR r.status<>'approved' OR a.result_id IS NULL
      OR nullif(btrim(a.approver_name),'') IS NULL
      OR a.analytical_value->>'revision_number' IS DISTINCT FROM r.revision_number::text
      OR a.analytical_value->>'canonical_unit' IS DISTINCT FROM r.canonical_unit
      OR a.analytical_value->>'entered_value' IS DISTINCT FROM r.entered_value
      OR a.analytical_value->>'entered_unit' IS DISTINCT FROM r.entered_unit
      OR a.analytical_value->'canonical_value' IS DISTINCT FROM coalesce(to_jsonb(r.canonical_value),'null'::jsonb)
      OR a.analytical_value->>'qualifier' IS DISTINCT FROM r.qualifier
      OR a.analytical_value->>'is_below_mdl' IS DISTINCT FROM r.is_below_mdl::text
      -- Approval-time method identity must survive later catalogue edits.
      OR (r.is_calculated IS NOT TRUE AND upper(btrim(a.metadata->>'method_code')) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2'))
      OR r.is_calculated IS NULL
      OR a.analytical_value->>'is_calculated' IS DISTINCT FROM r.is_calculated::text
      OR (r.is_calculated IS TRUE AND (
         r.calculation_provenance_id IS NULL
         OR a.analytical_value->>'calculation_provenance_id' IS DISTINCT FROM r.calculation_provenance_id::text
         OR NOT EXISTS (SELECT 1 FROM public.result_calculation_provenance c
           WHERE c.id=r.calculation_provenance_id AND c.result_id=r.id AND c.organization_id=lab)
      ))
   )
 ) THEN RAISE EXCEPTION 'Complete current approval snapshots required' USING ERRCODE='23514'; END IF;

 -- Once an original exists, preserve its exact metadata version. The
 -- amendment procedure compares every previously issued analytical row.
 SELECT c.manifest->'report_metadata_version',c.manifest->>'lab_certificate_logo_rgb'
 INTO metadata_version,logo_rgb
 FROM public.issued_certificates c WHERE c.project_id=p.id AND c.organization_id=lab;
 IF NOT FOUND THEN
   metadata_version:='2'::jsonb;
   SELECT setting_value INTO logo_rgb FROM public.lab_settings
    WHERE organization_id=lab AND setting_key='lab_certificate_logo_rgb';
 END IF;
 IF metadata_version IS NOT NULL AND metadata_version NOT IN ('1'::jsonb,'2'::jsonb) THEN
   RAISE EXCEPTION 'Unsupported certificate metadata version' USING ERRCODE='23514';
 END IF;
 SELECT jsonb_build_object(
   'schema_version',1,'certificate_number','COA-'||upper(replace(p.id::text,'-','')),
   'version',1,'organization_id',lab,'project_id',p.id,
   'project_code',p.code,'project_title',p.title,'location',p.location,
   'collection_date',p.sample_collection_date,'receipt_date',p.sample_receipt_date,
   'analysis_start',p.analysis_start_date,'analysis_end',p.analysis_end_date,
   'release_date',p.results_issued_date,'released_by',p.released_by_name,
   'issuer_id',_actor,'issuer_name',issuer,
   'lab_name',o.name,'lab_address',(SELECT setting_value FROM public.lab_settings
       WHERE organization_id=lab AND setting_key='lab_address' ORDER BY updated_at DESC,id LIMIT 1),
   'lab_phone',(SELECT setting_value FROM public.lab_settings WHERE organization_id=lab AND setting_key='lab_phone'),
   'lab_email',(SELECT setting_value FROM public.lab_settings WHERE organization_id=lab AND setting_key='lab_email'),
   'lab_accreditation',coalesce(o.accreditation,(SELECT setting_value FROM public.lab_settings WHERE organization_id=lab AND setting_key='lab_accreditation')),
   'lab_manager_name',(SELECT setting_value FROM public.lab_settings WHERE organization_id=lab AND setting_key='lab_manager_name'),
   'lab_qa_contact_name',(SELECT setting_value FROM public.lab_settings WHERE organization_id=lab AND setting_key='lab_qa_contact_name'),
   'client_name',cl.name,'client_address',cl.address,
   'include_calculated',_include_calculated,
   'excluded_calculated_count',(SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id
       WHERE s.project_id=p.id AND r.is_calculated IS TRUE AND NOT _include_calculated),
   'results',(SELECT jsonb_agg(jsonb_build_object(
       'result_id',r.id,'sample_id',s.sample_id,'field_id',s.field_id,'matrix',s.matrix,
       'collection_date',s.collection_date,'depth',s.depth,'location',s.location,
       'metadata',a.metadata || jsonb_build_object('mdl_text',a.metadata->>'mdl','loq_text',a.metadata->>'loq'),'analytical_value',a.analytical_value ||
           jsonb_build_object('canonical_value_text',a.analytical_value->>'canonical_value'),
       'approved_at',a.approved_at,'approver_name',a.approver_name
     ) || CASE WHEN metadata_version IS NOT NULL THEN jsonb_build_object(
       'sampling_type',s.sample_type,'collection_time',s.collection_time,
       'container_types',s.container_type,'container_count',s.container_count
     ) ELSE '{}'::jsonb END || CASE WHEN metadata_version='2'::jsonb THEN jsonb_build_object(
       'sample_record_id',s.id,'sample_condition',s.sample_condition,'preservation_type',s.preservation_type
     ) ELSE '{}'::jsonb END ORDER BY s.sample_id,s.id,r.id)
     FROM public.samples s JOIN public.results r ON r.sample_id=s.id
     JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.approved_at=r.approved_at
       AND a.approved_by=r.approved_by AND a.organization_id=lab AND a.sample_id=s.id
     WHERE s.project_id=p.id AND (_include_calculated OR r.is_calculated IS NOT TRUE))
 ) || CASE WHEN metadata_version IS NOT NULL THEN jsonb_build_object(
   'report_metadata_version',metadata_version,'sampler_name',p.sampler_name,
   'sampler_company',p.sampler_company,
   'sample_count',(SELECT count(*) FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab)
 ) ELSE '{}'::jsonb END || CASE WHEN nullif(logo_rgb,'') IS NOT NULL
   THEN jsonb_build_object('lab_certificate_logo_rgb',logo_rgb) ELSE '{}'::jsonb END
 INTO manifest FROM public.organizations o JOIN public.clients cl ON cl.id=p.client_id AND cl.organization_id=lab
 WHERE o.id=lab;
 IF manifest IS NULL OR octet_length(manifest::text)>5000000 THEN
   RAISE EXCEPTION 'Certificate source unavailable or too large' USING ERRCODE='54000';
 END IF;
 RETURN manifest::text;
END;
$$;
REVOKE ALL ON FUNCTION public.certificate_source(uuid,uuid,boolean) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.certificate_source(uuid,uuid,boolean) TO service_role;

-- #16/#42: retain staff suspension metadata and immutable access-change audit evidence.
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
            'lab_email','lab_accreditation','lab_tagline','lab_type','lab_manager_name','lab_qa_contact_name','lab_certificate_logo_rgb')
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
 WHEN 'organizations' THEN tbl:='organizations'; scope:='x.id=$1';
 WHEN 'profiles' THEN tbl:='profiles';
   payload:='jsonb_build_object(''id'',x.id,''organization_id'',x.organization_id,''full_name'',x.full_name,''email'',x.email,''created_at'',x.created_at,''updated_at'',x.updated_at,''deactivated_at'',x.deactivated_at,''deactivated_by'',x.deactivated_by)';
 WHEN 'lab_settings' THEN tbl:='lab_settings';
   scope:=scope||' AND x.setting_key IN (''lab_name'',''lab_short_name'',''lab_address'',''lab_phone'',''lab_email'',''lab_accreditation'',''lab_tagline'',''lab_type'',''lab_manager_name'',''lab_qa_contact_name'',''lab_certificate_logo_rgb'')';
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

