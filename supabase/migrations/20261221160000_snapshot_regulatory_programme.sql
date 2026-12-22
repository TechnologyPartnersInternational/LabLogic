-- REP-16: include the project regulatory programme in new issued artifacts.
-- Historical originals without this field remain unchanged; amended sources
-- inherit the original recorded value, never current editable project data.
CREATE OR REPLACE FUNCTION public.scoped_report_source(_actor uuid,_project_id uuid,_include_calculated boolean,_report_id uuid,_kind text,_sample_ids uuid[],_scope_token text)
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
 FROM public.profiles pr WHERE pr.id=_actor AND pr.deactivated_at IS NULL;
 IF lab IS NULL OR issuer IS NULL OR NOT EXISTS (
   SELECT 1 FROM public.user_roles u WHERE u.user_id=_actor AND u.organization_id=lab AND u.role='qa_officer'
 ) THEN RAISE EXCEPTION 'Named laboratory QA officer required' USING ERRCODE='42501'; END IF;
 IF _include_calculated IS NULL THEN
   RAISE EXCEPTION 'Explicit calculated result inclusion decision required' USING ERRCODE='23514';
 END IF;
 SELECT * INTO p FROM public.projects WHERE id=_project_id AND organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project unavailable' USING ERRCODE='42501'; END IF;
 IF p.status<>'active' OR p.results_issued_date IS NOT NULL OR p.released_at IS NOT NULL THEN
   RAISE EXCEPTION 'Scoped reporting requires an unreleased active project' USING ERRCODE='23514';
 END IF;
 IF _report_id IS NULL OR _kind IS NULL OR _kind NOT IN ('interim','partial') OR _sample_ids IS NULL
   OR cardinality(_sample_ids) NOT BETWEEN 1 AND 500
   OR cardinality(_sample_ids)<>(SELECT count(DISTINCT x) FROM unnest(_sample_ids) x)
   OR _scope_token IS NULL OR _scope_token IS DISTINCT FROM public.scoped_report_token(lab,p.id) THEN
   RAISE EXCEPTION 'Invalid or stale scoped report confirmation' USING ERRCODE='40001';
 END IF;
 IF (SELECT count(*) FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.status<>'cancelled' AND s.id=ANY(_sample_ids))<>cardinality(_sample_ids)
   OR NOT EXISTS (SELECT 1 FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.status<>'cancelled' AND NOT(s.id=ANY(_sample_ids)))
   OR (SELECT e.all_approved FROM public.project_release_evidence_for_scope(p.id,lab,_sample_ids) e) IS DISTINCT FROM true THEN
   RAISE EXCEPTION 'Select a proper subset of complete independently approved samples' USING ERRCODE='23514';
 END IF;
 IF _kind='interim' AND EXISTS (
   SELECT 1 FROM public.samples s CROSS JOIN LATERAL public.project_release_evidence_for_scope(p.id,lab,ARRAY[s.id]) e
   WHERE s.project_id=p.id AND s.organization_id=lab AND s.status<>'cancelled'
     AND NOT(s.id=ANY(_sample_ids)) AND e.all_approved
 ) THEN RAISE EXCEPTION 'Interim report must include all currently eligible samples' USING ERRCODE='23514'; END IF;
 IF EXISTS (SELECT 1 FROM public.samples s WHERE s.project_id=p.id AND s.organization_id IS DISTINCT FROM lab) THEN
   RAISE EXCEPTION 'Inconsistent project scope' USING ERRCODE='23514';
 END IF;
 SELECT count(*) INTO result_count FROM public.results r JOIN public.samples s ON s.id=r.sample_id
 WHERE s.project_id=p.id AND s.id=ANY(_sample_ids) AND s.status<>'cancelled';
 IF result_count=0 OR result_count>2000 THEN
   RAISE EXCEPTION 'Certificate result count outside supported range' USING ERRCODE='54000';
 END IF;
 IF EXISTS (
   SELECT 1 FROM public.samples s WHERE s.project_id=p.id AND s.id=ANY(_sample_ids) AND
     (s.organization_id IS DISTINCT FROM lab OR (s.status='cancelled' AND NOT EXISTS (
       SELECT 1 FROM public.sample_cancellation_requests q JOIN public.sample_cancellation_authorizations a
        ON a.request_id=q.id AND a.organization_id=q.organization_id AND a.action='cancelled'
       WHERE q.sample_id=s.id AND q.organization_id=lab)) OR (s.status<>'cancelled' AND (s.status='released' OR NOT EXISTS (
       SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND (_include_calculated OR r.is_calculated IS NOT TRUE)
     ))))
 ) OR EXISTS (
   SELECT 1 FROM public.results r JOIN public.samples s ON s.id=r.sample_id
   LEFT JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.approved_at=r.approved_at
       AND a.approved_by=r.approved_by AND a.organization_id=lab AND a.sample_id=s.id
   WHERE s.project_id=p.id AND s.id=ANY(_sample_ids) AND s.status<>'cancelled' AND (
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

 metadata_version:='2'::jsonb;
 SELECT setting_value INTO logo_rgb FROM public.lab_settings
 WHERE organization_id=lab AND setting_key='lab_certificate_logo_rgb';

 SELECT jsonb_build_object(
   'schema_version',1,'certificate_number',(CASE _kind WHEN 'interim' THEN 'IR-' ELSE 'PR-' END)||upper(replace(_report_id::text,'-','')),
   'report_kind',_kind,'scoped_report_id',_report_id,'final_certificate_number','COA-'||upper(replace(p.id::text,'-','')),
   'scope_token',_scope_token,
   'omitted_samples',(SELECT jsonb_agg(jsonb_build_object('sample_record_id',s.id,'sample_id',s.sample_id,'status',s.status) ORDER BY s.sample_id,s.id)
      FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.status<>'cancelled' AND NOT(s.id=ANY(_sample_ids))),
   'version',1,'organization_id',lab,'project_id',p.id,
   'project_code',p.code,'project_title',p.title,'location',p.location,
   'collection_date',p.sample_collection_date,'receipt_date',p.sample_receipt_date,
   'analysis_start',p.analysis_start_date,'analysis_end',NULL,
   'release_date',(statement_timestamp() AT TIME ZONE 'UTC')::date,'released_by',issuer,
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
       WHERE s.project_id=p.id AND s.id=ANY(_sample_ids) AND s.status<>'cancelled' AND r.is_calculated IS TRUE AND NOT _include_calculated),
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
     WHERE s.project_id=p.id AND s.id=ANY(_sample_ids) AND s.status<>'cancelled' AND (_include_calculated OR r.is_calculated IS NOT TRUE))
 ) || CASE WHEN metadata_version IS NOT NULL THEN jsonb_build_object(
   'report_metadata_version',metadata_version,'sampler_name',p.sampler_name,
   'sampler_company',p.sampler_company,
   'sample_count',(SELECT count(*) FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.id=ANY(_sample_ids) AND s.status<>'cancelled')
 ) ELSE '{}'::jsonb END || CASE WHEN nullif(logo_rgb,'') IS NOT NULL
   THEN jsonb_build_object('lab_certificate_logo_rgb',logo_rgb) ELSE '{}'::jsonb END
 || CASE WHEN EXISTS(SELECT 1 FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.status='cancelled')
 THEN jsonb_build_object('cancelled_samples',(SELECT jsonb_agg(jsonb_build_object('sample_id',s.sample_id,'sample_record_id',s.id) ORDER BY s.sample_id,s.id)
 FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.status='cancelled')) ELSE '{}'::jsonb END
 || jsonb_build_object('regulatory_program',p.regulatory_program)
 INTO manifest FROM public.organizations o JOIN public.clients cl ON cl.id=p.client_id AND cl.organization_id=lab
 WHERE o.id=lab;
 IF manifest IS NULL OR octet_length(manifest::text)>5000000 THEN
   RAISE EXCEPTION 'Certificate source unavailable or too large' USING ERRCODE='54000';
 END IF;
 RETURN manifest::text;
END;
$$;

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
 WHERE s.project_id=p.id AND s.status<>'cancelled';
 IF result_count=0 OR result_count>2000 THEN
   RAISE EXCEPTION 'Certificate result count outside supported range' USING ERRCODE='54000';
 END IF;
 IF EXISTS (
   SELECT 1 FROM public.samples s WHERE s.project_id=p.id AND
     (s.organization_id IS DISTINCT FROM lab OR (s.status='cancelled' AND NOT EXISTS (
       SELECT 1 FROM public.sample_cancellation_requests q JOIN public.sample_cancellation_authorizations a
        ON a.request_id=q.id AND a.organization_id=q.organization_id AND a.action='cancelled'
       WHERE q.sample_id=s.id AND q.organization_id=lab)) OR (s.status<>'cancelled' AND (s.status<>'released' OR NOT EXISTS (
       SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND (_include_calculated OR r.is_calculated IS NOT TRUE)
     ))))
 ) OR EXISTS (
   SELECT 1 FROM public.results r JOIN public.samples s ON s.id=r.sample_id
   LEFT JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.approved_at=r.approved_at
       AND a.approved_by=r.approved_by AND a.organization_id=lab AND a.sample_id=s.id
   WHERE s.project_id=p.id AND s.status<>'cancelled' AND (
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
       WHERE s.project_id=p.id AND s.status<>'cancelled' AND r.is_calculated IS TRUE AND NOT _include_calculated),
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
     WHERE s.project_id=p.id AND s.status<>'cancelled' AND (_include_calculated OR r.is_calculated IS NOT TRUE))
 ) || CASE WHEN metadata_version IS NOT NULL THEN jsonb_build_object(
   'report_metadata_version',metadata_version,'sampler_name',p.sampler_name,
   'sampler_company',p.sampler_company,
   'sample_count',(SELECT count(*) FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.status<>'cancelled')
 ) ELSE '{}'::jsonb END || CASE WHEN nullif(logo_rgb,'') IS NOT NULL
   THEN jsonb_build_object('lab_certificate_logo_rgb',logo_rgb) ELSE '{}'::jsonb END
 || CASE WHEN EXISTS(SELECT 1 FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.status='cancelled')
 THEN jsonb_build_object('cancelled_samples',(SELECT jsonb_agg(jsonb_build_object('sample_id',s.sample_id,'sample_record_id',s.id) ORDER BY s.sample_id,s.id)
 FROM public.samples s WHERE s.project_id=p.id AND s.organization_id=lab AND s.status='cancelled')) ELSE '{}'::jsonb END
 || CASE WHEN NOT EXISTS(SELECT 1 FROM public.issued_certificates c WHERE c.project_id=p.id AND c.organization_id=lab)
 AND EXISTS(SELECT 1 FROM public.scoped_project_reports x WHERE x.project_id=p.id AND x.organization_id=lab)
 THEN jsonb_build_object('prior_scoped_reports',(SELECT jsonb_agg(x.report_number ORDER BY x.issued_at,x.id)
   FROM public.scoped_project_reports x WHERE x.project_id=p.id AND x.organization_id=lab)) ELSE '{}'::jsonb END
 || CASE WHEN NOT EXISTS(SELECT 1 FROM public.issued_certificates c WHERE c.project_id=p.id AND c.organization_id=lab)
 THEN jsonb_build_object('regulatory_program',p.regulatory_program)
 ELSE coalesce((SELECT CASE WHEN c.manifest ? 'regulatory_program'
   THEN jsonb_build_object('regulatory_program',c.manifest->'regulatory_program') ELSE '{}'::jsonb END
   FROM public.issued_certificates c WHERE c.project_id=p.id AND c.organization_id=lab),'{}'::jsonb) END
 INTO manifest FROM public.organizations o JOIN public.clients cl ON cl.id=p.client_id AND cl.organization_id=lab
 WHERE o.id=lab;
 IF manifest IS NULL OR octet_length(manifest::text)>5000000 THEN
   RAISE EXCEPTION 'Certificate source unavailable or too large' USING ERRCODE='54000';
 END IF;
 RETURN manifest::text;
END;
$$;
