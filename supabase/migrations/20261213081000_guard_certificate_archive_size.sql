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
