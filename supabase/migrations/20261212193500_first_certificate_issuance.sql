-- LL-07 #40: immutable first issuance by a named QA officer. Only the
-- authenticated server renderer may submit PDF bytes; browsers never supply them.
CREATE TABLE public.issued_certificates (
 project_id uuid PRIMARY KEY REFERENCES public.projects(id) ON DELETE RESTRICT,
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 certificate_number text NOT NULL UNIQUE,
 version integer NOT NULL DEFAULT 1 CHECK (version=1),
 release_date date NOT NULL,
 issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 issued_by uuid NOT NULL,
 issuer_name text NOT NULL CHECK (btrim(issuer_name)<>''),
 manifest jsonb NOT NULL,
 pdf_bytes bytea NOT NULL CHECK (octet_length(pdf_bytes) BETWEEN 8 AND 10000000)
);
ALTER TABLE public.issued_certificates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.issued_certificates FROM PUBLIC, anon, authenticated, service_role;

-- Build report content from current approval events, not from a browser,
-- mutable parameter configurations or historical superseded approval events.
CREATE FUNCTION public.certificate_source(_actor uuid,_project_id uuid,_include_calculated boolean)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 lab uuid;
 issuer text;
 p public.projects%ROWTYPE;
 manifest jsonb;
 result_count bigint;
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
     ) ORDER BY s.sample_id,s.id,r.id)
     FROM public.samples s JOIN public.results r ON r.sample_id=s.id
     JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.approved_at=r.approved_at
       AND a.approved_by=r.approved_by AND a.organization_id=lab AND a.sample_id=s.id
     WHERE s.project_id=p.id AND (_include_calculated OR r.is_calculated IS NOT TRUE))
 ) INTO manifest FROM public.organizations o JOIN public.clients cl ON cl.id=p.client_id AND cl.organization_id=lab
 WHERE o.id=lab;
 IF manifest IS NULL OR octet_length(manifest::text)>5000000 THEN
   RAISE EXCEPTION 'Certificate source unavailable or too large' USING ERRCODE='54000';
 END IF;
 RETURN manifest::text;
END;
$$;
REVOKE ALL ON FUNCTION public.certificate_source(uuid,uuid,boolean) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.certificate_source(uuid,uuid,boolean) TO service_role;

CREATE FUNCTION public.store_first_certificate(_actor uuid,_project_id uuid,_include_calculated boolean,_manifest text,_pdf_base64 text)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 source jsonb;
 existing public.issued_certificates%ROWTYPE;
 pdf bytea;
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
   RAISE EXCEPTION 'Certificate evidence changed; regenerate from current evidence' USING ERRCODE='40001';
 END IF;
 IF _pdf_base64 IS NULL OR length(_pdf_base64)>14000000 THEN
   RAISE EXCEPTION 'Invalid certificate artifact size' USING ERRCODE='22023';
 END IF;
 pdf:=decode(_pdf_base64,'base64');
 IF octet_length(pdf)<8 OR octet_length(pdf)>10000000 OR substring(pdf FROM 1 FOR 5)<>convert_to('%PDF-','UTF8') THEN
   RAISE EXCEPTION 'Invalid certificate PDF' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.issued_certificates(project_id,organization_id,certificate_number,release_date,issued_by,issuer_name,manifest,pdf_bytes)
 VALUES(_project_id,(source->>'organization_id')::uuid,source->>'certificate_number',
   (source->>'release_date')::date,_actor,source->>'issuer_name',source,pdf);
 RETURN source->>'certificate_number';
END;
$$;
REVOKE ALL ON FUNCTION public.store_first_certificate(uuid,uuid,boolean,text,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.store_first_certificate(uuid,uuid,boolean,text,text) TO service_role;

CREATE FUNCTION public.get_issued_certificate(_project_id uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE lab uuid:=public.get_my_org_id(); actor uuid:=auth.uid(); answer jsonb;
BEGIN
 IF actor IS NULL OR lab IS NULL OR NOT EXISTS (
   SELECT 1 FROM public.user_roles u WHERE u.user_id=actor AND u.organization_id=lab
    AND u.role IN ('admin','lab_supervisor','qa_officer')
 ) OR NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab) THEN
   RAISE EXCEPTION 'Laboratory certificate access required' USING ERRCODE='42501';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.user_roles u WHERE u.user_id=actor AND u.organization_id=lab
    AND u.role IN ('admin','qa_officer')) AND EXISTS (
   SELECT 1 FROM public.issued_certificates c
   CROSS JOIN LATERAL jsonb_array_elements(c.manifest->'results') a
   JOIN public.results r ON r.id=(a->>'result_id')::uuid AND r.organization_id=lab
   WHERE c.project_id=_project_id AND c.organization_id=lab
     AND NOT public.result_department_role(r.parameter_config_id,true)
 ) THEN RAISE EXCEPTION 'Certificate includes results outside assigned department' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('number',c.certificate_number,'version',c.version,'release_date',c.release_date,
   'issued_at',c.issued_at,'issuer_name',c.issuer_name,'pdf_base64',encode(c.pdf_bytes,'base64'))
 INTO answer FROM public.issued_certificates c WHERE c.project_id=_project_id AND c.organization_id=lab;
 RETURN answer::text;
END;
$$;
REVOKE ALL ON FUNCTION public.get_issued_certificate(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_issued_certificate(uuid) TO authenticated;
