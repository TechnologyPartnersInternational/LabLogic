-- CI-only nonzero evidence for the separately committed validation fixture.
WITH project AS (
 SELECT p.* FROM public.projects p JOIN public.organizations o ON o.id=p.organization_id
 WHERE p.id='f6000000-0000-4000-8000-000000000010' AND o.slug='workflow-lab'
 AND p.status='completed' AND p.released_at IS NOT NULL
), result AS (
 SELECT r.* FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
 JOIN project p ON p.id=s.project_id AND p.organization_id=s.organization_id
 WHERE r.id='f6000000-0000-4000-8000-000000000015' AND r.status='approved' AND s.status='released'
), flags AS (
 SELECT v.* FROM public.validation_errors v JOIN result r ON r.id=v.result_id AND r.organization_id=v.organization_id
), audit AS (
 SELECT a.* FROM public.audit_logs a JOIN flags v ON v.id=a.entity_id AND v.organization_id=a.organization_id
 WHERE a.entity_type='validation_errors'
)
SELECT jsonb_build_object(
 'project',(SELECT to_jsonb(p) FROM project p),
 'result',(SELECT to_jsonb(r) FROM result r),
 'validation_flags',(SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM flags v),
 'validation_audit',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM audit a)
)::text
WHERE (SELECT count(*) FROM project)=1 AND (SELECT count(*) FROM result)=1
 AND (SELECT count(*) FROM flags)=4
 AND EXISTS (SELECT 1 FROM flags WHERE id='f6000000-0000-4000-8000-000000000016'
   AND resolved AND resolved_by='f6000000-0000-4000-8000-000000000005'
   AND resolved_by_name='Synthetic QA Approver' AND override_reason='Check confirmed by QA'
   AND resolved_at IS NOT NULL AND resolved_result_updated_at IS NOT NULL)
 AND EXISTS (SELECT 1 FROM flags WHERE id='f6000000-0000-4000-8000-000000000017'
   AND resolved AND resolved_result_updated_at IS NULL)
 AND EXISTS (SELECT 1 FROM flags WHERE id='f6000000-0000-4000-8000-000000000018' AND NOT resolved)
 AND EXISTS (SELECT 1 FROM flags WHERE id='f6000000-0000-4000-8000-000000000019'
   AND error_code='LATE' AND resolved AND resolved_by='f6000000-0000-4000-8000-000000000005'
   AND resolved_by_name='Synthetic QA Approver' AND override_reason='Independent QA checked the late warning'
   AND resolved_at IS NOT NULL AND resolved_result_updated_at IS NOT NULL)
 AND (SELECT count(*) FROM audit WHERE action='create')=4
 AND (SELECT count(*) FROM audit WHERE action='update')=2
 AND EXISTS (SELECT 1 FROM audit a JOIN flags v ON v.id=a.entity_id
   WHERE a.action='update' AND a.user_id=v.resolved_by AND v.id='f6000000-0000-4000-8000-000000000019'
   AND a.new_value->>'override_reason'=v.override_reason
   AND (a.new_value->>'resolved_result_updated_at')::timestamptz=v.resolved_result_updated_at)
 AND EXISTS (SELECT 1 FROM audit a JOIN flags v ON v.id=a.entity_id
   WHERE a.action='update' AND a.user_id=v.resolved_by AND v.id='f6000000-0000-4000-8000-000000000016'
   AND a.new_value->>'override_reason'=v.override_reason
   AND (a.new_value->>'resolved_result_updated_at')::timestamptz=v.resolved_result_updated_at);
