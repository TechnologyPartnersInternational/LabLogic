-- #39/#40: distinguish the recorded project release date from the date of
-- actual certificate issuance. Preserve existing immutable bytes and manifests;
-- subsequent versions carry both the original date and their own issue date.
-- Use the existing named-QA, exact-manifest and project-lock checks. Never
-- replace an existing certificate or derive an issue date from release data.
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
 original_issued_at timestamptz;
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
 SELECT c.manifest->'report_metadata_version',c.manifest->>'lab_certificate_logo_rgb',c.issued_at
 INTO metadata_version,logo_rgb,original_issued_at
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
   'issue_date',(coalesce(original_issued_at,statement_timestamp()) AT TIME ZONE 'Africa/Lagos')::date,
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

CREATE OR REPLACE FUNCTION public.store_first_certificate(_actor uuid,_project_id uuid,_include_calculated boolean,_manifest text,_pdf_base64 text)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 source jsonb;
 existing public.issued_certificates%ROWTYPE;
 pdf bytea;
 issued_time timestamptz;
BEGIN
 -- Serialize concurrent issuance. The original may never be replaced.
 PERFORM 1 FROM public.projects p JOIN public.profiles pr ON pr.organization_id=p.organization_id
  WHERE p.id=_project_id AND pr.id=_actor FOR NO KEY UPDATE OF p;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project unavailable' USING ERRCODE='42501'; END IF;
 source:=public.certificate_source(_actor,_project_id,_include_calculated)::jsonb;
 SELECT * INTO existing FROM public.issued_certificates WHERE project_id=_project_id;
 IF FOUND THEN
   RAISE EXCEPTION 'Certificate already issued; retrieve the stored original' USING ERRCODE='23505';
 END IF;
 IF _manifest IS NULL OR source IS DISTINCT FROM _manifest::jsonb THEN
   RAISE EXCEPTION 'Certificate evidence changed; regenerate from current evidence' USING ERRCODE='PT409';
 END IF;
 IF _pdf_base64 IS NULL OR length(_pdf_base64)>14000000 THEN
   RAISE EXCEPTION 'Invalid certificate artifact size' USING ERRCODE='22023';
 END IF;
 pdf:=decode(_pdf_base64,'base64');
 IF octet_length(pdf)<8 OR octet_length(pdf)>10000000 OR substring(pdf FROM 1 FOR 5)<>convert_to('%PDF-','UTF8') THEN
   RAISE EXCEPTION 'Invalid certificate PDF' USING ERRCODE='22023';
 END IF;
 -- Capture the actual storage authorization instant once. If rendering or
 -- lock acquisition crossed the laboratory's midnight, reject and regenerate.
 issued_time:=clock_timestamp();
 IF (source->>'issue_date')::date IS DISTINCT FROM (issued_time AT TIME ZONE 'Africa/Lagos')::date THEN
   RAISE EXCEPTION 'Certificate issue date changed; regenerate' USING ERRCODE='PT409';
 END IF;
 INSERT INTO public.issued_certificates(project_id,organization_id,certificate_number,release_date,issued_at,issued_by,issuer_name,manifest,pdf_bytes)
 VALUES(_project_id,(source->>'organization_id')::uuid,source->>'certificate_number',
   (source->>'release_date')::date,issued_time,_actor,source->>'issuer_name',source,pdf);
 RETURN source->>'certificate_number';
END;
$$;

CREATE OR REPLACE FUNCTION public.certificate_amendment_source(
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
   RAISE EXCEPTION 'Certificate version changed; retrieve the latest before amendment' USING ERRCODE='PT409';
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
   'issue_date',(statement_timestamp() AT TIME ZONE 'Africa/Lagos')::date,
   'original_issue_date',(original.issued_at AT TIME ZONE 'Africa/Lagos')::date,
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

CREATE OR REPLACE FUNCTION public.store_certificate_amendment(
 _actor uuid,_project_id uuid,_include_calculated boolean,_expected_version integer,_reason text,_manifest text,_pdf_base64 text
) RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE source jsonb; pdf bytea; issued_time timestamptz;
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
   RAISE EXCEPTION 'Amendment evidence changed; regenerate' USING ERRCODE='PT409';
 END IF;
 IF _pdf_base64 IS NULL OR length(_pdf_base64)>14000000 THEN
   RAISE EXCEPTION 'Invalid certificate artifact size' USING ERRCODE='22023';
 END IF;
 pdf:=decode(_pdf_base64,'base64');
 IF octet_length(pdf)<8 OR octet_length(pdf)>10000000 OR substring(pdf FROM 1 FOR 5)<>convert_to('%PDF-','UTF8') THEN
   RAISE EXCEPTION 'Invalid certificate PDF' USING ERRCODE='22023';
 END IF;
 issued_time:=clock_timestamp();
 IF (source->>'issue_date')::date IS DISTINCT FROM (issued_time AT TIME ZONE 'Africa/Lagos')::date
    OR (source->>'amendment_date')::date IS DISTINCT FROM (issued_time AT TIME ZONE 'Africa/Lagos')::date THEN
   RAISE EXCEPTION 'Certificate amendment issue date changed; regenerate' USING ERRCODE='PT409';
 END IF;
 INSERT INTO public.issued_certificate_amendments(project_id,organization_id,version,amends_version,issued_at,issued_by,issuer_name,reason,manifest,pdf_bytes)
 VALUES(_project_id,(source->>'organization_id')::uuid,(source->>'version')::integer,_expected_version,
   issued_time,_actor,source->>'issuer_name',source->>'amendment_reason',source,pdf);
 RETURN source->>'certificate_number';
END;
$$;
