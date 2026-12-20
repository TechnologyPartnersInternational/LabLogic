-- #24: cancelled samples never inflate active completion or release evidence.
-- An actual terminal cancellation ledger is required. Existing approved evidence gates remain unchanged.
CREATE OR REPLACE FUNCTION public.project_release_evidence(_project_id uuid,_lab uuid)
RETURNS TABLE(total_samples bigint,completed_samples bigint,released_samples bigint,total_results bigint,approved_results bigint,all_approved boolean)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $evidence$
WITH sample_evidence AS (
 SELECT s.organization_id IS NOT DISTINCT FROM _lab AS own_sample,
        s.status='released' AS released,
        NOT (
          s.organization_id IS DISTINCT FROM _lab OR s.status='cancelled'
         OR NOT EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=s.id)
         OR EXISTS (
           SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND (
             r.organization_id IS DISTINCT FROM _lab OR r.status<>'approved'
             OR nullif(btrim(r.entered_value),'') IS NULL
             OR (r.is_calculated IS NOT TRUE AND EXISTS (
                SELECT 1 FROM public.parameter_configs rc JOIN public.methods rm ON rm.id=rc.method_id AND rm.organization_id=_lab
                WHERE rc.id=r.parameter_config_id AND rc.organization_id=_lab AND upper(btrim(rm.code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2')))
             OR (r.is_calculated IS NOT TRUE AND EXISTS (
                SELECT 1 FROM public.result_approval_snapshots ap
                WHERE ap.result_id=r.id AND ap.organization_id=_lab AND ap.sample_id=r.sample_id
                  AND ap.approved_at=r.approved_at AND ap.approved_by=r.approved_by
                  AND upper(btrim(ap.metadata->>'method_code')) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2')))
             OR (r.is_calculated AND (NOT public.hardness_provenance_current(r.id,r.calculation_provenance_id,false)
               OR NOT EXISTS (SELECT 1 FROM public.result_calculation_provenance cp WHERE cp.id=r.calculation_provenance_id
                 AND cp.result_id=r.id AND cp.organization_id=_lab AND cp.sample_id=r.sample_id
                 AND cp.output_value=r.canonical_value AND cp.output_value::text=r.entered_value
                 AND cp.output_unit=r.canonical_unit AND cp.output_unit=r.entered_unit)))
             -- A status alone is insufficient. The exact current approval must
             -- already be usable as certificate evidence before locking the project.
             OR r.is_calculated IS NULL
             OR NOT EXISTS (
                SELECT 1 FROM public.result_approval_snapshots ap
                WHERE ap.result_id=r.id AND ap.organization_id=_lab AND ap.sample_id=r.sample_id
                  AND ap.approved_at=r.approved_at AND ap.approved_by=r.approved_by
                  AND nullif(btrim(ap.approver_name),'') IS NOT NULL
                  AND ap.analytical_value->>'revision_number' IS NOT DISTINCT FROM r.revision_number::text
                  AND ap.analytical_value->>'canonical_unit' IS NOT DISTINCT FROM r.canonical_unit
                  AND ap.analytical_value->>'entered_value' IS NOT DISTINCT FROM r.entered_value
                  AND ap.analytical_value->>'entered_unit' IS NOT DISTINCT FROM r.entered_unit
                  AND ap.analytical_value->'canonical_value' IS NOT DISTINCT FROM coalesce(to_jsonb(r.canonical_value),'null'::jsonb)
                  AND ap.analytical_value->>'qualifier' IS NOT DISTINCT FROM r.qualifier
                  AND ap.analytical_value->>'is_below_mdl' IS NOT DISTINCT FROM r.is_below_mdl::text
                  AND ap.analytical_value->>'is_calculated' IS NOT DISTINCT FROM r.is_calculated::text
                  AND (r.is_calculated IS NOT TRUE OR ap.analytical_value->>'calculation_provenance_id' IS NOT DISTINCT FROM r.calculation_provenance_id::text)
             )
             OR r.entered_by IS NULL OR r.reviewed_by IS NULL OR r.reviewed_at IS NULL
             OR r.approved_by IS NULL OR r.approved_at IS NULL
             OR r.entered_by=r.reviewed_by OR r.entered_by=r.approved_by OR r.reviewed_by=r.approved_by
             OR NOT EXISTS (
               SELECT 1 FROM public.parameter_configs c WHERE c.id=r.parameter_config_id AND c.organization_id=_lab AND c.matrix=s.matrix
             )
           )
         )
        ) AS eligible,
        (SELECT count(*) FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab) AS n_results,
        (SELECT count(*) FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab AND r.status='approved') AS n_approved
 FROM public.samples s WHERE s.project_id=_project_id
 AND (s.status<>'cancelled' OR s.organization_id IS DISTINCT FROM _lab OR NOT EXISTS (
  SELECT 1 FROM public.sample_cancellation_requests q JOIN public.sample_cancellation_authorizations a
   ON a.request_id=q.id AND a.organization_id=q.organization_id AND a.action='cancelled'
  WHERE q.sample_id=s.id AND q.organization_id=_lab))
)
SELECT count(*) FILTER (WHERE own_sample),
       count(*) FILTER (WHERE own_sample AND eligible),
       count(*) FILTER (WHERE own_sample AND released),
       coalesce(sum(n_results) FILTER (WHERE own_sample),0)::bigint,
       coalesce(sum(n_approved) FILTER (WHERE own_sample),0)::bigint,
       count(*)>0 AND coalesce(bool_and(eligible),false)
FROM sample_evidence;
$evidence$;
REVOKE ALL ON FUNCTION public.project_release_evidence(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;


CREATE OR REPLACE FUNCTION public.release_project(_project_id uuid, _release_notes text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  released_time timestamptz;
  actor_name text;
  project_row public.projects%ROWTYPE;
BEGIN
  -- Under READ COMMITTED the queries after acquisition of the parent lock
  -- see child writes committed by the previous lock holder. Fail closed at
  -- snapshot isolation instead of accepting potentially stale results.
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'Release requires read committed isolation' USING ERRCODE='25001';
  END IF;
  IF actor IS NULL OR lab IS NULL OR NOT (
      public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)) THEN
    RAISE EXCEPTION 'Authorized laboratory release role required' USING ERRCODE='42501';
  END IF;
  SELECT p.* INTO project_row FROM public.projects p
    WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  IF project_row.status<>'active' OR project_row.results_issued_date IS NOT NULL
     OR project_row.released_at IS NOT NULL THEN
    RAISE EXCEPTION 'Only an unreleased active project can be released' USING ERRCODE='23514';
  END IF;
  IF (SELECT e.all_approved FROM public.project_release_evidence(_project_id,lab) e) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Every sample must have complete, independently approved laboratory results' USING ERRCODE='23514';
  END IF;
  SELECT nullif(btrim(p.full_name),'') INTO actor_name FROM public.profiles p
    WHERE p.id=actor AND p.organization_id=lab;
  IF actor_name IS NULL THEN
    RAISE EXCEPTION 'A named release officer is required before release' USING ERRCODE='23514';
  END IF;
  released_time:=clock_timestamp();
  -- Both writes and the existing audit triggers participate in this transaction.
  UPDATE public.samples SET status='released'
    WHERE project_id=_project_id AND status NOT IN ('released','cancelled');
  UPDATE public.projects SET status='completed',
    results_issued_date=(released_time AT TIME ZONE 'Africa/Lagos')::date,
    released_at=released_time, released_by=actor, released_by_name=actor_name,
    release_notes=nullif(btrim(_release_notes),'')
    WHERE id=_project_id;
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

