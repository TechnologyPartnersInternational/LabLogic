-- CI-only: require nonempty evidence from the actual issued qualified-LOQ fixture.
WITH project AS (
 SELECT p.* FROM public.projects p JOIN public.organizations o ON o.id=p.organization_id
 WHERE p.id='f2510000-0000-4000-8000-000000000008' AND o.slug='synthetic-loq-lab'
 AND p.status='completed' AND p.results_issued_date IS NOT NULL
), results AS (
 SELECT r.* FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 JOIN project p ON p.id=s.project_id AND p.organization_id=s.organization_id
 WHERE r.status='approved' AND r.entered_value='0.23456' AND r.canonical_value=0.23456
 AND r.qualifier='below_loq' AND r.entered_by<>r.reviewed_by AND r.reviewed_by<>r.approved_by
 AND r.entered_by<>r.approved_by
), approvals AS (
 SELECT a.* FROM public.result_approval_snapshots a JOIN results r ON r.id=a.result_id
 AND r.organization_id=a.organization_id AND r.approved_at=a.approved_at AND r.approved_by=a.approved_by
), certificate AS (
 SELECT c.* FROM public.issued_certificates c JOIN project p ON p.id=c.project_id AND p.organization_id=c.organization_id
 JOIN auth.users u ON u.id=c.issued_by AND u.email='ci-loq-certificate-qa@lablogic.test'
 WHERE c.version=1 AND c.release_date=p.results_issued_date AND c.issuer_name='CI LOQ QA'
 AND octet_length(c.pdf_bytes)>8 AND substring(c.pdf_bytes FROM 1 FOR 5)=convert_to('%PDF-','UTF8')
), expected(id,policy,reference) AS (
 VALUES ('f2510000-0000-4000-8000-000000000013'::uuid,'qualified_value'::text,'Synthetic SOP v1'::text),
 ('f2510000-0000-4000-8000-000000000016'::uuid,NULL::text,NULL::text)
)
SELECT jsonb_build_object(
 'project',(SELECT to_jsonb(p) FROM project p),
 'results',(SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM results r),
 'approvals',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.result_id) FROM approvals a),
 'certificate',(SELECT (to_jsonb(c)-'pdf_bytes') || jsonb_build_object('pdf_base64',encode(c.pdf_bytes,'base64')) FROM certificate c)
)::text
WHERE (SELECT count(*) FROM project)=1 AND (SELECT count(*) FROM results)=2
 AND (SELECT count(*) FROM approvals)=2 AND (SELECT count(*) FROM certificate)=1
 AND (SELECT jsonb_array_length(manifest->'results') FROM certificate)=2
 AND NOT EXISTS (
 SELECT 1 FROM expected e WHERE
 (SELECT count(*) FROM approvals a WHERE a.result_id=e.id
 AND (a.metadata->>'report_below_loq_as') IS NOT DISTINCT FROM e.policy
 AND (a.metadata->>'loq_reporting_reference') IS NOT DISTINCT FROM e.reference
 AND (a.metadata->>'mdl')::numeric=0.1 AND (a.metadata->>'loq')::numeric=0.5
 AND (a.metadata->>'decimal_places')::integer=3
 AND a.analytical_value->>'entered_value'='0.23456'
 AND (a.analytical_value->>'canonical_value')::numeric=0.23456
 AND a.analytical_value->>'qualifier'='below_loq')<>1
 OR (SELECT count(*) FROM certificate c CROSS JOIN LATERAL jsonb_array_elements(c.manifest->'results') v
 WHERE v->>'result_id'=e.id::text
 AND (v->'metadata'->>'report_below_loq_as') IS NOT DISTINCT FROM e.policy
 AND (v->'metadata'->>'loq_reporting_reference') IS NOT DISTINCT FROM e.reference
 AND (v->'metadata'->>'mdl')::numeric=0.1 AND (v->'metadata'->>'loq')::numeric=0.5
 AND (v->'metadata'->>'decimal_places')::integer=3
 AND v->'analytical_value'->>'entered_value'='0.23456'
 AND (v->'analytical_value'->>'canonical_value_text')::numeric=0.23456
 AND v->'analytical_value'->>'qualifier'='below_loq')<>1
 );
