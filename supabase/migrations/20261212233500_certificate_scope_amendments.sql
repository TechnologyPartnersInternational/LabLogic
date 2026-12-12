-- LL-07 #40/#42: controlled scope-only certificate amendments. The original
-- and every issued version remain immutable. No released result is edited.
-- Changes to released analytical results, client metadata or signature SOP
-- require a separately approved workflow; this RPC cannot make those changes.
CREATE TABLE public.issued_certificate_amendments (
 project_id uuid NOT NULL REFERENCES public.issued_certificates(project_id) ON DELETE RESTRICT,
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 version integer NOT NULL CHECK (version BETWEEN 2 AND 1000),
 amends_version integer NOT NULL CHECK (amends_version=version-1),
 issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 issued_by uuid NOT NULL,
 issuer_name text NOT NULL CHECK (btrim(issuer_name)<>''),
 reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
 manifest jsonb NOT NULL,
 pdf_bytes bytea NOT NULL CHECK (octet_length(pdf_bytes) BETWEEN 8 AND 10000000),
 PRIMARY KEY(project_id,version)
);
ALTER TABLE public.issued_certificate_amendments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.issued_certificate_amendments FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.certificate_amendment_source(
 _actor uuid,_project_id uuid,_include_calculated boolean,_expected_version integer,_reason text
) RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 original public.issued_certificates%ROWTYPE;
 latest public.issued_certificate_amendments%ROWTYPE;
 prior jsonb;
 full_source jsonb;
 selected_source jsonb;
 current_version integer;
 normalized_reason text:=btrim(_reason);
 result jsonb;
BEGIN
 IF _expected_version IS NULL OR _expected_version NOT BETWEEN 1 AND 999
    OR normalized_reason IS NULL OR length(normalized_reason) NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'Current certificate version and amendment reason required' USING ERRCODE='22023';
 END IF;
 -- The existing source RPC verifies a named current QA officer, tenant,
 -- complete released approvals and the explicit inclusion decision.
 selected_source:=public.certificate_source(_actor,_project_id,_include_calculated)::jsonb;
 full_source:=CASE WHEN _include_calculated THEN selected_source
   ELSE public.certificate_source(_actor,_project_id,true)::jsonb END;
 SELECT * INTO original FROM public.issued_certificates
   WHERE project_id=_project_id AND organization_id=(selected_source->>'organization_id')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Original issued certificate required' USING ERRCODE='23514'; END IF;
 SELECT * INTO latest FROM public.issued_certificate_amendments
   WHERE project_id=_project_id AND organization_id=original.organization_id
   ORDER BY version DESC LIMIT 1;
 current_version:=coalesce(latest.version,1);
 prior:=coalesce(latest.manifest,original.manifest);
 IF current_version<>_expected_version THEN
   RAISE EXCEPTION 'Certificate version changed; retrieve the latest before amendment' USING ERRCODE='40001';
 END IF;
 IF prior->'include_calculated' IS NOT DISTINCT FROM to_jsonb(_include_calculated) THEN
   RAISE EXCEPTION 'No reporting scope change requested' USING ERRCODE='23514';
 END IF;
 -- Every previously published result must still match its original approved
 -- evidence exactly, even if omitted in the new version. The measured set
 -- may not change. No mutable analytical configuration is used.
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(full_source->'results') AS candidate(v)
    WHERE v->'analytical_value'->>'is_calculated'='true') THEN
   RAISE EXCEPTION 'No calculated result scope to amend' USING ERRCODE='23514';
 END IF;
 IF original.release_date IS DISTINCT FROM (full_source->>'release_date')::date
   OR EXISTS (SELECT 1 FROM jsonb_array_elements(original.manifest->'results') AS oldrow(v)
      WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(full_source->'results') AS newrow(v) WHERE newrow.v=oldrow.v))
   OR EXISTS (SELECT 1 FROM public.issued_certificate_amendments a
      CROSS JOIN LATERAL jsonb_array_elements(a.manifest->'results') AS oldrow(v)
      WHERE a.project_id=_project_id AND a.organization_id=original.organization_id
      AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(full_source->'results') AS newrow(v) WHERE newrow.v=oldrow.v))
   OR (SELECT coalesce(jsonb_agg(v ORDER BY v->>'result_id'),'[]'::jsonb)
       FROM jsonb_array_elements(original.manifest->'results') AS item(v)
       WHERE v->'analytical_value'->>'is_calculated'='false')
      IS DISTINCT FROM
      (SELECT coalesce(jsonb_agg(v ORDER BY v->>'result_id'),'[]'::jsonb)
       FROM jsonb_array_elements(full_source->'results') AS item(v)
       WHERE v->'analytical_value'->>'is_calculated'='false') THEN
   RAISE EXCEPTION 'Released analytical evidence differs from issued record; separate correction required' USING ERRCODE='23514';
 END IF;
 -- Freeze original lab/client/project metadata, release date and number.
 -- Only reporting scope, the current named authorizer and amendment fields
 -- may differ; actual analytical data come from immutable approval snapshots.
 result:=original.manifest || jsonb_build_object(
   'version',current_version+1,'amends_version',current_version,
   'original_certificate_number',original.certificate_number,
   'amendment_reason',normalized_reason,
   'amendment_date',(statement_timestamp() AT TIME ZONE 'Africa/Lagos')::date,
   'issuer_id',_actor,'issuer_name',selected_source->>'issuer_name',
   'include_calculated',_include_calculated,
   'excluded_calculated_count',selected_source->'excluded_calculated_count',
   'results',selected_source->'results');
 IF octet_length(result::text)>5000000 THEN
   RAISE EXCEPTION 'Amended certificate source too large' USING ERRCODE='54000';
 END IF;
 RETURN result::text;
END;
$$;
REVOKE ALL ON FUNCTION public.certificate_amendment_source(uuid,uuid,boolean,integer,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.certificate_amendment_source(uuid,uuid,boolean,integer,text) TO service_role;

CREATE FUNCTION public.store_certificate_amendment(
 _actor uuid,_project_id uuid,_include_calculated boolean,_expected_version integer,_reason text,_manifest text,_pdf_base64 text
) RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE source jsonb; pdf bytea;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Certificate amendment requires read committed isolation' USING ERRCODE='25001';
 END IF;
 -- Same project lock as first issuance; stale concurrent amendment fails.
 PERFORM 1 FROM public.projects p JOIN public.profiles pr ON pr.organization_id=p.organization_id
   WHERE p.id=_project_id AND pr.id=_actor FOR NO KEY UPDATE OF p;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project unavailable' USING ERRCODE='42501'; END IF;
 source:=public.certificate_amendment_source(_actor,_project_id,_include_calculated,_expected_version,_reason)::jsonb;
 IF _manifest IS NULL OR source IS DISTINCT FROM _manifest::jsonb THEN
   RAISE EXCEPTION 'Amendment evidence changed; regenerate' USING ERRCODE='40001';
 END IF;
 IF _pdf_base64 IS NULL OR length(_pdf_base64)>14000000 THEN
   RAISE EXCEPTION 'Invalid certificate artifact size' USING ERRCODE='22023';
 END IF;
 pdf:=decode(_pdf_base64,'base64');
 IF octet_length(pdf)<8 OR octet_length(pdf)>10000000 OR substring(pdf FROM 1 FOR 5)<>convert_to('%PDF-','UTF8') THEN
   RAISE EXCEPTION 'Invalid certificate PDF' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.issued_certificate_amendments(project_id,organization_id,version,amends_version,issued_by,issuer_name,reason,manifest,pdf_bytes)
 VALUES(_project_id,(source->>'organization_id')::uuid,(source->>'version')::integer,_expected_version,
   _actor,source->>'issuer_name',source->>'amendment_reason',source,pdf);
 RETURN source->>'certificate_number';
END;
$$;
REVOKE ALL ON FUNCTION public.store_certificate_amendment(uuid,uuid,boolean,integer,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.store_certificate_amendment(uuid,uuid,boolean,integer,text,text,text) TO service_role;

-- Null version retrieves latest; explicit version retrieves that immutable
-- artifact only. First-issuance RPC remains compatible with existing clients.
CREATE FUNCTION public.get_issued_certificate_version(_project_id uuid,_version integer DEFAULT NULL)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE lab uuid:=public.get_my_org_id(); actor uuid:=auth.uid(); answer jsonb;
 original public.issued_certificates%ROWTYPE; amended public.issued_certificate_amendments%ROWTYPE;
 selected_manifest jsonb; chosen integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR NOT EXISTS (
   SELECT 1 FROM public.user_roles u WHERE u.user_id=actor AND u.organization_id=lab
     AND u.role IN ('admin','qa_officer','lab_supervisor')
 ) OR NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab) THEN
   RAISE EXCEPTION 'Laboratory certificate access required' USING ERRCODE='42501';
 END IF;
 IF _version IS NOT NULL AND _version NOT BETWEEN 1 AND 1000 THEN
   RAISE EXCEPTION 'Invalid certificate version' USING ERRCODE='22023';
 END IF;
 SELECT * INTO original FROM public.issued_certificates WHERE project_id=_project_id AND organization_id=lab;
 IF NOT FOUND THEN RETURN NULL; END IF;
 chosen:=coalesce(_version,(SELECT max(version) FROM public.issued_certificate_amendments
   WHERE project_id=_project_id AND organization_id=lab),1);
 IF chosen=1 THEN
   selected_manifest:=original.manifest;
   answer:=jsonb_build_object('number',original.certificate_number,'version',1,'release_date',original.release_date,
    'issued_at',original.issued_at,'issuer_name',original.issuer_name,'pdf_base64',encode(original.pdf_bytes,'base64'));
 ELSE
   SELECT * INTO amended FROM public.issued_certificate_amendments
     WHERE project_id=_project_id AND organization_id=lab AND version=chosen;
   IF NOT FOUND THEN RETURN NULL; END IF;
   selected_manifest:=amended.manifest;
   answer:=jsonb_build_object('number',original.certificate_number,'version',chosen,'release_date',original.release_date,
    'issued_at',amended.issued_at,'issuer_name',amended.issuer_name,'pdf_base64',encode(amended.pdf_bytes,'base64'));
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.user_roles u WHERE u.user_id=actor AND u.organization_id=lab
    AND u.role IN ('admin','qa_officer')) AND EXISTS (
   SELECT 1 FROM jsonb_array_elements(selected_manifest->'results') a
   LEFT JOIN public.results r ON r.id=(a->>'result_id')::uuid AND r.organization_id=lab
   WHERE r.id IS NULL OR NOT coalesce(public.result_department_role(r.parameter_config_id,true),false)
 ) THEN RAISE EXCEPTION 'Certificate includes results outside assigned department' USING ERRCODE='42501'; END IF;
 RETURN (answer || jsonb_build_object('include_calculated',selected_manifest->'include_calculated'))::text;
END;
$$;
REVOKE ALL ON FUNCTION public.get_issued_certificate_version(uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_issued_certificate_version(uuid,integer) TO authenticated;

-- LL-07 #42 DATA-06/DATA-08: tenant-scoped released analytical records export.
-- Read-only, one database snapshot, no production data changes or retention policy.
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
    SELECT a.id,a.entity_type,a.entity_id,a.action,a.user_id,a.actor_source,a.created_at,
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
    'issued_certificate',(SELECT (to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64')) FROM public.issued_certificates c WHERE c.project_id=_project_id AND c.organization_id=lab),
    'certificate_amendments',coalesce((SELECT jsonb_agg((to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64')) ORDER BY c.version)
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

-- #42: administrator-only, consistent tenant operational archive.
-- Deliberately excludes authentication secrets, invitation tokens, notifications,
-- arbitrary settings, and binary objects. This is not a database backup.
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
    FROM (SELECT id,entity_type,entity_id,action,user_id,actor_source,created_at,previous_value,new_value,reason
          FROM public.audit_logs WHERE organization_id=lab
          AND entity_type IN ('projects','samples','results','parameters','parameter_configs',
              'methods','calculation_rule_configs','validation_rule_configs','user_roles')
          ORDER BY created_at,id LIMIT 10001) x;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive := archive || jsonb_build_object('audit_events',collection);
  -- Check byte count before materializing binary certificate payloads.
  IF ((SELECT coalesce(sum(octet_length(pdf_bytes)),0) FROM public.issued_certificates WHERE organization_id=lab)
     +(SELECT coalesce(sum(octet_length(pdf_bytes)),0) FROM public.issued_certificate_amendments WHERE organization_id=lab))>15000000 THEN
    RAISE EXCEPTION 'Certificate PDFs exceed interactive export limit' USING ERRCODE='54000';
  END IF;
  SELECT coalesce(jsonb_agg((to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64')) ORDER BY c.project_id),'[]'::jsonb) INTO collection
    FROM (SELECT * FROM public.issued_certificates WHERE organization_id=lab ORDER BY project_id LIMIT 10001) c;
  IF jsonb_array_length(collection)>10000 THEN RAISE EXCEPTION 'Laboratory archive exceeds interactive export limit' USING ERRCODE='54000'; END IF;
  archive:=archive || jsonb_build_object('issued_certificates',collection);
  SELECT coalesce(jsonb_agg((to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64')) ORDER BY c.project_id,c.version),'[]'::jsonb) INTO collection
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
