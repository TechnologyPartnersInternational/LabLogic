-- CI-only nonzero evidence for the three-department issued certificate.
WITH project AS (
 SELECT p.* FROM public.projects p JOIN public.organizations o ON o.id=p.organization_id
 WHERE p.id='f4700000-0000-4000-8000-000000000005' AND o.slug='three-department-synthetic-lab'
 AND p.status='completed' AND p.released_at IS NOT NULL AND p.released_by IS NOT NULL
 AND p.results_issued_date IS NOT NULL
), sample AS (
 SELECT s.* FROM public.samples s JOIN project p ON s.project_id=p.id AND s.organization_id=p.organization_id
 WHERE s.id='f4700000-0000-4000-8000-000000000006' AND s.status='released'
), results AS (
 SELECT r.* FROM public.results r JOIN sample s ON r.sample_id=s.id AND r.organization_id=s.organization_id
 WHERE r.status='approved'
), approvals AS (
 SELECT a.* FROM public.result_approval_snapshots a JOIN results r ON r.id=a.result_id AND r.organization_id=a.organization_id
), certificate AS (
 SELECT c.* FROM public.issued_certificates c JOIN project p ON p.id=c.project_id AND p.organization_id=c.organization_id
 WHERE c.version=1 AND c.release_date=p.results_issued_date AND c.issuer_name='CI Pilot QA'
 AND c.certificate_number='COA-'||upper(replace(p.id::text,'-',''))
 AND octet_length(c.pdf_bytes)>8 AND substring(c.pdf_bytes FROM 1 FOR 5)=convert_to('%PDF-','UTF8')
 AND c.manifest->'include_calculated'='false'::jsonb
), roles AS (
 SELECT u.user_id,u.role,u.department_id,u.organization_id,a.email
 FROM public.user_roles u JOIN auth.users a ON a.id=u.user_id
 JOIN project p ON p.organization_id=u.organization_id
 WHERE a.email IN ('ci-pilot-certificate-qa@lablogic.test','ci-pilot-certificate-reader@lablogic.test')
), feedback_audit AS (
 SELECT a.* FROM public.audit_logs a JOIN results r ON r.id=a.entity_id AND r.organization_id=a.organization_id
 WHERE r.id='f4700000-0000-4000-8000-000000000060' AND a.entity_type='results' AND a.action='update'
 AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL
 AND (
   (a.new_value->>'status'='draft' AND a.previous_value->>'status' IN ('pending_review','reviewed'))
   OR (a.previous_value->>'status'='draft' AND a.new_value->>'status'='pending_review')
   OR (a.previous_value->>'status'='draft' AND a.new_value->>'status'='draft'
       AND a.previous_value->>'analyst_notes' IS DISTINCT FROM a.new_value->>'analyst_notes')
 )
), notifications AS (
 SELECT n.* FROM public.notifications n JOIN results r ON r.id=n.entity_id AND r.organization_id=n.organization_id
 WHERE r.id='f4700000-0000-4000-8000-000000000060' AND n.entity_type='result'
), expected_returns(actor,old_status,reason,value) AS (
 VALUES ('f4700000-0000-4000-8000-000000000030'::uuid,'pending_review','Supervisor: check transcription',38.0::numeric),
 ('f4700000-0000-4000-8000-000000000003'::uuid,'reviewed','QA: confirm repeat',39.0::numeric)
), expected(id,value) AS (
 VALUES ('f4700000-0000-4000-8000-000000000060'::uuid,40.0::numeric),
 ('f4700000-0000-4000-8000-000000000061'::uuid,0.5::numeric),
 ('f4700000-0000-4000-8000-000000000062'::uuid,12::numeric)
)
SELECT jsonb_build_object(
 'project',(SELECT to_jsonb(p) FROM project p),
 'sample',(SELECT to_jsonb(s) FROM sample s),
 'results',(SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM results r),
 'approvals',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.result_id,a.approved_at) FROM approvals a),
 'certificate',(SELECT (to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64')) FROM certificate c),
 'roles',(SELECT jsonb_agg(to_jsonb(u) ORDER BY u.user_id,u.role,u.department_id) FROM roles u),
 'feedback_audit',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM feedback_audit a),
 'notifications',(SELECT jsonb_agg(to_jsonb(n) ORDER BY n.id) FROM notifications n)
)::text
WHERE (SELECT count(*) FROM project)=1 AND (SELECT count(*) FROM sample)=1
 AND (SELECT count(*) FROM results)=3 AND (SELECT count(*) FROM approvals)=3
 AND (SELECT count(*) FROM certificate)=1
 AND (SELECT count(*) FROM roles)=4
 AND (SELECT count(*) FROM feedback_audit)=6
 AND (SELECT count(*) FROM notifications)=11
 AND NOT EXISTS (SELECT 1 FROM expected_returns e WHERE
   (SELECT count(*) FROM feedback_audit a WHERE a.user_id=e.actor
    AND a.previous_value->>'status'=e.old_status AND a.new_value->>'status'='draft'
    AND a.new_value->>'rejection_reason'=e.reason
    AND (a.previous_value->>'canonical_value')::numeric=e.value)<>1
   OR (SELECT count(*) FROM notifications n WHERE n.source_user_id=e.actor
    AND n.user_id='f4700000-0000-4000-8000-000000000020'
    AND n.title='Result returned for correction' AND n.link='/results'
    AND position(e.reason IN n.message)>0)<>1
 )
 AND (SELECT count(*) FROM feedback_audit a WHERE a.user_id='f4700000-0000-4000-8000-000000000020'
   AND a.previous_value->>'status'='draft' AND a.new_value->>'status'='pending_review')=2
 AND (SELECT count(*) FROM feedback_audit a WHERE a.user_id='f4700000-0000-4000-8000-000000000020'
   AND a.previous_value->>'status'='draft' AND a.new_value->>'status'='draft'
   AND ((a.new_value->>'analyst_notes'='Transcription checked' AND (a.new_value->>'canonical_value')::numeric=39)
   OR (a.new_value->>'analyst_notes'='Repeat confirmed' AND (a.new_value->>'canonical_value')::numeric=40)))=2
 AND (SELECT count(*) FROM roles u JOIN certificate c ON c.issued_by=u.user_id
 WHERE u.role='qa_officer' AND u.email='ci-pilot-certificate-qa@lablogic.test')=1
 AND (SELECT count(*) FROM roles WHERE role='lab_supervisor' AND email='ci-pilot-certificate-reader@lablogic.test'
 AND department_id IN ('f4700000-0000-4000-8000-000000000010','f4700000-0000-4000-8000-000000000011','f4700000-0000-4000-8000-000000000012'))=3
 AND (SELECT count(DISTINCT department_id) FROM roles WHERE email='ci-pilot-certificate-reader@lablogic.test')=3
 AND NOT EXISTS (SELECT 1 FROM expected e WHERE NOT EXISTS (
   SELECT 1 FROM results r JOIN approvals a ON a.result_id=r.id AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.id=e.id AND r.canonical_value=e.value AND NOT r.is_calculated
   AND a.approved_by='f4700000-0000-4000-8000-000000000003'
   AND (a.analytical_value->>'canonical_value')::numeric=e.value
 ))
 AND (SELECT jsonb_array_length(c.manifest->'results') FROM certificate c)=3
 AND NOT EXISTS (SELECT 1 FROM expected e WHERE NOT EXISTS (
   SELECT 1 FROM certificate c CROSS JOIN LATERAL jsonb_array_elements(c.manifest->'results') a
   WHERE a->>'result_id'=e.id::text AND (a->'analytical_value'->>'canonical_value_text')::numeric=e.value
   AND a->'analytical_value'->>'is_calculated'='false'
 ));
