-- #24: independently approved sample-level interim and partial reports.
-- No project/sample release status changes. Retain exact artifacts and bind the
-- chosen scope to a fresh evidence token; later final issuance is independent.
CREATE TABLE public.scoped_project_reports (
 id uuid PRIMARY KEY,
 project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE RESTRICT,
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 kind text NOT NULL CHECK (kind IN ('interim','partial')),
 report_number text NOT NULL UNIQUE,
 issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 issued_by uuid NOT NULL,
 manifest jsonb NOT NULL,
 pdf_bytes bytea NOT NULL CHECK (octet_length(pdf_bytes) BETWEEN 8 AND 10000000)
);
CREATE INDEX scoped_project_reports_project_idx ON public.scoped_project_reports(organization_id,project_id,issued_at,id);
ALTER TABLE public.scoped_project_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scoped_project_reports FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.guard_scoped_project_report() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 RAISE EXCEPTION 'Issued scoped reports are immutable' USING ERRCODE='42501';
END;
$$;
REVOKE ALL ON FUNCTION public.guard_scoped_project_report() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_scoped_project_report BEFORE UPDATE OR DELETE ON public.scoped_project_reports
 FOR EACH ROW EXECUTE FUNCTION public.guard_scoped_project_report();

CREATE OR REPLACE FUNCTION public.project_release_evidence_for_scope(_project_id uuid,_lab uuid,_sample_ids uuid[])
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
 FROM public.samples s WHERE s.project_id=_project_id AND (_sample_ids IS NULL OR s.id=ANY(_sample_ids))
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
REVOKE ALL ON FUNCTION public.project_release_evidence_for_scope(uuid,uuid,uuid[]) FROM PUBLIC,anon,authenticated,service_role;
-- All final and scoped readiness now share exactly the same evidence predicate.
CREATE OR REPLACE FUNCTION public.project_release_evidence(_project_id uuid,_lab uuid)
RETURNS TABLE(total_samples bigint,completed_samples bigint,released_samples bigint,total_results bigint,approved_results bigint,all_approved boolean)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT * FROM public.project_release_evidence_for_scope(_project_id,_lab,NULL)
$$;
REVOKE ALL ON FUNCTION public.project_release_evidence(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.scoped_report_token(_lab uuid,_project uuid) RETURNS text
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $$
DECLARE evidence jsonb;
BEGIN
 IF (SELECT count(*) FROM public.samples s WHERE s.project_id=_project)>500
 OR (SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id=_project)>10000 THEN
   RAISE EXCEPTION 'Scoped report project exceeds interactive evidence limit' USING ERRCODE='54000';
 END IF;
 SELECT jsonb_build_object('project',to_jsonb(p),'samples',(SELECT jsonb_agg(to_jsonb(s) ORDER BY s.id)
   FROM public.samples s WHERE s.project_id=p.id),
   'result_revisions',(SELECT jsonb_agg(jsonb_build_array(r.id,r.sample_id,r.organization_id,r.revision_number,r.status,r.updated_at,r.approved_at,r.approved_by) ORDER BY r.id)
     FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id=p.id))
 INTO evidence FROM public.projects p WHERE p.id=_project AND p.organization_id=_lab;
 IF evidence IS NULL THEN RAISE EXCEPTION 'Project unavailable' USING ERRCODE='42501'; END IF;
 RETURN encode(pg_catalog.sha256(convert_to(evidence::text,'UTF8')),'hex');
END;
$$;
REVOKE ALL ON FUNCTION public.scoped_report_token(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.get_scoped_report_register_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); p public.projects%ROWTYPE; qa boolean; token text;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'qa_officer'),false) THEN
   RAISE EXCEPTION 'Laboratory reporting access required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO p FROM public.projects WHERE id=_project_id AND organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Project unavailable' USING ERRCODE='42501'; END IF;
 qa:=coalesce(public.has_role(actor,'qa_officer'),false) AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL;
 IF qa THEN token:=public.scoped_report_token(lab,p.id); END IF;
 RETURN jsonb_build_object('actor_id',actor,'organization_id',lab,'project_id',p.id,'can_issue',qa,'scope_token',token,
  'samples',CASE WHEN qa THEN coalesce((SELECT jsonb_agg(jsonb_build_object('id',s.id,'sample_id',s.sample_id,'status',s.status,
    'eligible',e.all_approved) ORDER BY s.sample_id,s.id)
    FROM public.samples s CROSS JOIN LATERAL public.project_release_evidence_for_scope(p.id,lab,ARRAY[s.id]) e
    WHERE s.project_id=p.id AND s.organization_id=lab AND s.status<>'cancelled'),'[]'::jsonb) ELSE '[]'::jsonb END,
  'reports',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'number',x.report_number,'kind',x.kind,'issued_at',x.issued_at,
     'sample_count',x.manifest->'sample_count') ORDER BY x.issued_at DESC,x.id)
     FROM public.scoped_project_reports x WHERE x.project_id=p.id AND x.organization_id=lab),'[]'::jsonb));
END;
$$;
REVOKE ALL ON FUNCTION public.get_scoped_report_register_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_scoped_report_register_for_actor(uuid,uuid,uuid) TO authenticated;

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
 INTO manifest FROM public.organizations o JOIN public.clients cl ON cl.id=p.client_id AND cl.organization_id=lab
 WHERE o.id=lab;
 IF manifest IS NULL OR octet_length(manifest::text)>5000000 THEN
   RAISE EXCEPTION 'Certificate source unavailable or too large' USING ERRCODE='54000';
 END IF;
 RETURN manifest::text;
END;
$$;
REVOKE ALL ON FUNCTION public.scoped_report_source(uuid,uuid,boolean,uuid,text,uuid[],text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.scoped_report_source(uuid,uuid,boolean,uuid,text,uuid[],text) TO service_role;



CREATE FUNCTION public.store_scoped_report(_actor uuid,_project_id uuid,_include_calculated boolean,_report_id uuid,_kind text,_sample_ids uuid[],_scope_token text,_manifest text,_pdf_base64 text)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $$
DECLARE source jsonb; pdf bytea;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Scoped issuance requires read committed isolation' USING ERRCODE='25001';
 END IF;
 PERFORM 1 FROM public.projects p JOIN public.profiles pr ON pr.organization_id=p.organization_id
 WHERE p.id=_project_id AND pr.id=_actor FOR NO KEY UPDATE OF p;
 IF NOT FOUND THEN RAISE EXCEPTION 'Project unavailable' USING ERRCODE='42501'; END IF;
 source:=public.scoped_report_source(_actor,_project_id,_include_calculated,_report_id,_kind,_sample_ids,_scope_token)::jsonb;
 IF _manifest IS NULL OR source IS DISTINCT FROM _manifest::jsonb THEN
   RAISE EXCEPTION 'Scoped report evidence changed; reconfirm' USING ERRCODE='40001';
 END IF;
 IF _pdf_base64 IS NULL OR length(_pdf_base64)>14000000 THEN
   RAISE EXCEPTION 'Invalid report artifact' USING ERRCODE='22023';
 END IF;
 pdf:=decode(_pdf_base64,'base64');
 IF octet_length(pdf) NOT BETWEEN 8 AND 10000000 OR substring(pdf FROM 1 FOR 5)<>convert_to('%PDF-','UTF8') THEN
   RAISE EXCEPTION 'Invalid report PDF' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.scoped_project_reports(id,project_id,organization_id,kind,report_number,issued_by,manifest,pdf_bytes)
 VALUES(_report_id,_project_id,(source->>'organization_id')::uuid,_kind,source->>'certificate_number',_actor,source,pdf);
 RETURN source->>'certificate_number';
END;
$$;
REVOKE ALL ON FUNCTION public.store_scoped_report(uuid,uuid,boolean,uuid,text,uuid[],text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.store_scoped_report(uuid,uuid,boolean,uuid,text,uuid[],text,text,text) TO service_role;

CREATE FUNCTION public.get_scoped_report_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_report_id uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); answer jsonb;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'qa_officer'),false) THEN
   RAISE EXCEPTION 'Laboratory report access required' USING ERRCODE='42501';
 END IF;
 SELECT jsonb_build_object('retrieved_by',actor,'organization_id',lab,'project_id',x.project_id,'id',x.id,
  'number',x.report_number,'kind',x.kind,'issued_at',x.issued_at,'pdf_base64',encode(x.pdf_bytes,'base64'),
  'pdf_sha256',encode(pg_catalog.sha256(x.pdf_bytes),'hex'))
 INTO answer FROM public.scoped_project_reports x JOIN public.projects p ON p.id=x.project_id AND p.organization_id=lab
 WHERE x.id=_report_id AND x.project_id=_project_id AND x.organization_id=lab;
 RETURN answer::text;
END;
$$;
REVOKE ALL ON FUNCTION public.get_scoped_report_for_actor(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_scoped_report_for_actor(uuid,uuid,uuid,uuid) TO authenticated;

-- Link any prior scoped reports in a newly issued final certificate.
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

