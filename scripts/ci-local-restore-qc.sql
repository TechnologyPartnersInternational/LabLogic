-- CI-only nonzero evidence for recorded QC assessment history.
\set QUIET 1
SET timezone='UTC';
\set QUIET 0
-- Require both original and corrected doses and exact historical revision tokens.
SELECT jsonb_agg(to_jsonb(q) ORDER BY q.id)::text
FROM public.qc_spike_assessments q
WHERE q.organization_id='f2300000-0000-4000-8000-000000000001'
HAVING count(*)=2 AND count(*) FILTER (WHERE q.supersedes_id IS NULL)=1
 AND count(*) FILTER (WHERE q.supersedes_id IS NOT NULL)=1;
