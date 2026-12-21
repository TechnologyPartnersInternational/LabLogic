-- CI-only evidence. Empty output means the nonzero synthetic invariants failed.
WITH lab AS (
 SELECT o.id, p.id AS profile_id, u.role
 FROM public.organizations o JOIN public.profiles p ON p.organization_id=o.id
 JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=o.id
 JOIN auth.users a ON a.id=p.id
 WHERE o.slug='ci-laboratory' AND a.email='ci-admin@lablogic.test' AND u.role='admin'
), project AS (
 SELECT p.* FROM public.projects p
 JOIN public.organizations o ON o.id=p.organization_id
 WHERE p.id='f3300000-0000-4000-8000-000000000008'
 AND o.slug='hardness-synthetic-lab' AND p.status='completed'
 AND p.released_at IS NOT NULL AND p.released_by IS NOT NULL
 AND p.results_issued_date IS NOT NULL
), sample AS (
 SELECT s.* FROM public.samples s JOIN project p ON s.project_id=p.id AND s.organization_id=p.organization_id
 WHERE s.id='f3300000-0000-4000-8000-000000000009' AND s.status='released'
), results AS (
 SELECT r.* FROM public.results r JOIN sample s ON r.sample_id=s.id AND r.organization_id=s.organization_id
 WHERE r.status='approved'
), approvals AS (
 SELECT a.* FROM public.result_approval_snapshots a JOIN results r ON r.id=a.result_id AND r.organization_id=a.organization_id
), proofs AS (
 SELECT q.* FROM public.result_calculation_provenance q JOIN results r ON r.id=q.result_id AND r.organization_id=q.organization_id
), certificate AS (
 SELECT c.* FROM public.issued_certificates c JOIN project p ON p.id=c.project_id AND p.organization_id=c.organization_id
 WHERE c.version=1 AND c.release_date=p.results_issued_date AND c.issued_by IS NOT NULL
 AND btrim(c.issuer_name)<>'' AND c.certificate_number='COA-'||upper(replace(p.id::text,'-',''))
 AND octet_length(c.pdf_bytes)>8 AND substring(c.pdf_bytes FROM 1 FOR 5)=convert_to('%PDF-','UTF8')
), amendment AS (
 SELECT a.* FROM public.issued_certificate_amendments a JOIN certificate c
 ON c.project_id=a.project_id AND c.organization_id=a.organization_id
 WHERE ((a.version=2 AND a.amends_version=1 AND a.reason='Correct reporting scope'
     AND a.manifest->'include_calculated'='false'::jsonb)
   OR (a.version=3 AND a.amends_version=2 AND a.reason='Restore approved calculated scope'
     AND a.manifest->'include_calculated'='true'::jsonb))
 AND octet_length(a.pdf_bytes)>8 AND substring(a.pdf_bytes FROM 1 FOR 5)=convert_to('%PDF-','UTF8')
)
SELECT jsonb_build_object(
 'registration', (SELECT to_jsonb(l) FROM lab l),
 'project', (SELECT to_jsonb(p) FROM project p),
 'sample', (SELECT to_jsonb(s) FROM sample s),
 'results', (SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM results r),
 'approval_history', (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.result_id,a.approved_at) FROM approvals a),
 'calculation_history', (SELECT jsonb_agg(to_jsonb(q) ORDER BY q.id) FROM proofs q),
 'issued_certificate', (SELECT (to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64')) FROM certificate c),
 'current_certificate_logo', (SELECT s.setting_value FROM public.lab_settings s JOIN project p ON p.organization_id=s.organization_id
   WHERE s.setting_key='lab_certificate_logo_rgb'),
 'certificate_amendments',(SELECT coalesce(jsonb_agg((to_jsonb(a)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(a.pdf_bytes,'base64')) ORDER BY a.version),'[]'::jsonb) FROM amendment a)
)::text
WHERE (SELECT count(*) FROM lab)=1
 AND (SELECT count(*) FROM project)=1 AND (SELECT count(*) FROM sample)=1
 AND (SELECT count(*) FROM results)=4
 AND EXISTS (SELECT 1 FROM results WHERE id='f3300000-0000-4000-8000-000000000018' AND canonical_value=50 AND NOT is_calculated)
 AND EXISTS (SELECT 1 FROM results WHERE id='f3300000-0000-4000-8000-000000000019' AND canonical_value=12 AND NOT is_calculated)
 AND EXISTS (SELECT 1 FROM results r JOIN proofs q ON q.id=r.calculation_provenance_id AND q.result_id=r.id
 WHERE r.id='f3300000-0000-4000-8000-000000000020' AND r.is_calculated AND r.canonical_value=174.266 AND q.output_value=174.266)
 AND EXISTS (SELECT 1 FROM results WHERE id='f3300000-0000-4000-8000-000000000022' AND canonical_value=150 AND NOT is_calculated AND calculation_provenance_id IS NULL)
 AND (SELECT count(*) FROM approvals)=6
 AND EXISTS (SELECT 1 FROM approvals WHERE result_id='f3300000-0000-4000-8000-000000000022' AND (analytical_value->>'canonical_value')::numeric=150 AND analytical_value->>'is_calculated'='false')
 AND EXISTS (SELECT 1 FROM approvals WHERE result_id='f3300000-0000-4000-8000-000000000020' AND (analytical_value->>'canonical_value')::numeric=149.296)
 AND EXISTS (SELECT 1 FROM approvals a JOIN results r ON a.result_id=r.id AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
 WHERE r.id='f3300000-0000-4000-8000-000000000020' AND (a.analytical_value->>'canonical_value')::numeric=174.266)
 AND (SELECT count(*) FROM certificate)=1
 -- Stub-only control path has no amendment. The actual edge path must have one.
 AND (NOT EXISTS (SELECT 1 FROM certificate WHERE issuer_name='CI Certificate QA') OR (
   (SELECT count(*) FROM amendment)=2
   AND (SELECT count(*) FROM certificate c WHERE c.manifest->>'lab_certificate_logo_rgb'=repeat('/wAA',28800))=1
   AND (SELECT count(*) FROM amendment a WHERE a.manifest->>'lab_certificate_logo_rgb'=repeat('/wAA',28800))=2
   AND EXISTS (SELECT 1 FROM public.lab_settings s JOIN project p ON p.organization_id=s.organization_id
     WHERE s.setting_key='lab_certificate_logo_rgb' AND s.setting_value=repeat('AAD/',28800))
   AND (SELECT count(*) FROM amendment a CROSS JOIN LATERAL jsonb_array_elements(a.manifest->'results') v
     WHERE v->>'result_id'='f3300000-0000-4000-8000-000000000022' AND (v->'analytical_value'->>'canonical_value_text')::numeric=150)=2
   AND NOT EXISTS (SELECT 1 FROM amendment a CROSS JOIN LATERAL jsonb_array_elements(a.manifest->'results') v
     WHERE a.version=2 AND v->'analytical_value'->>'is_calculated'='true')
   AND EXISTS (SELECT 1 FROM amendment a CROSS JOIN LATERAL jsonb_array_elements(a.manifest->'results') v
     WHERE a.version=3 AND v->>'result_id'='f3300000-0000-4000-8000-000000000020' AND (v->'analytical_value'->>'canonical_value_text')::numeric=174.266)
   AND NOT EXISTS (SELECT 1 FROM amendment a CROSS JOIN LATERAL jsonb_array_elements(a.manifest->'results') v
     WHERE a.version=3 AND v->'analytical_value'->>'canonical_value_text'='149.296')
 ))
 AND EXISTS (SELECT 1 FROM certificate c CROSS JOIN LATERAL jsonb_array_elements(c.manifest->'results') a
 WHERE a->>'result_id'='f3300000-0000-4000-8000-000000000020'
 AND (a->'analytical_value'->>'canonical_value_text')::numeric=174.266
 AND a->'analytical_value'->>'is_calculated'='true')
 AND EXISTS (SELECT 1 FROM certificate c CROSS JOIN LATERAL jsonb_array_elements(c.manifest->'results') a
 WHERE a->>'result_id'='f3300000-0000-4000-8000-000000000022'
 AND (a->'analytical_value'->>'canonical_value_text')::numeric=150
 AND a->'analytical_value'->>'is_calculated'='false')
 AND NOT EXISTS (SELECT 1 FROM certificate c CROSS JOIN LATERAL jsonb_array_elements(c.manifest->'results') a
 WHERE a->>'result_id'='f3300000-0000-4000-8000-000000000020'
 AND (a->'analytical_value'->>'canonical_value_text')::numeric=149.296)
 AND (SELECT count(*) FROM proofs)=2
 AND EXISTS (SELECT 1 FROM proofs WHERE output_value=149.296 AND jsonb_array_length(input_snapshots)=2)
 AND EXISTS (SELECT 1 FROM proofs WHERE output_value=174.266 AND jsonb_array_length(input_snapshots)=2)
 -- Historical calculation inputs must match their retained approval evidence
 -- exactly, not today's corrected values. JSONB comparison preserves numeric
 -- precision, and the cast preserves the original approval instant.
 AND NOT EXISTS (
   SELECT 1 FROM proofs q CROSS JOIN LATERAL jsonb_array_elements(q.input_snapshots) i
   WHERE NOT EXISTS (
     SELECT 1 FROM approvals a
     WHERE a.result_id::text=i->>'result_id'
       AND a.approved_at=(i->>'approved_at')::timestamptz
       AND a.approved_by::text=i->>'approved_by'
       AND a.organization_id=q.organization_id AND a.sample_id=q.sample_id
       AND a.metadata=i->'metadata' AND a.analytical_value=i->'analytical_value'
       AND a.analytical_value->>'is_calculated'='false'
   )
 )
 AND NOT EXISTS (
   SELECT 1 FROM proofs q
   WHERE (SELECT count(DISTINCT i->>'result_id') FROM jsonb_array_elements(q.input_snapshots) i)<>2
     OR NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(q.input_snapshots) i
       WHERE i->>'result_id'='f3300000-0000-4000-8000-000000000018'
         AND (i->'analytical_value'->>'canonical_value')::numeric=
           CASE WHEN q.output_value=149.296 THEN 40 WHEN q.output_value=174.266 THEN 50 END
     )
     OR NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(q.input_snapshots) i
       WHERE i->>'result_id'='f3300000-0000-4000-8000-000000000019'
         AND (i->'analytical_value'->>'canonical_value')::numeric=12
     )
 );
