-- #29 RES-21/REV-04/REV-05: expose only the feedback events for one authorized
-- result, never the underlying unrestricted audit snapshots. No workflow writes.
CREATE INDEX IF NOT EXISTS idx_audit_result_feedback_history
 ON public.audit_logs (organization_id,entity_id,created_at DESC,id DESC)
 WHERE entity_type='results';

CREATE FUNCTION public.result_feedback_history_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_result_id uuid,
 _expected_updated_at timestamptz,
 _before_created_at timestamptz DEFAULT NULL,_before_id uuid DEFAULT NULL
) RETURNS TABLE(
 id uuid,organization_id uuid,result_id uuid,result_updated_at timestamptz,
 created_at timestamptz,event_kind text,actor_id uuid,actor_name text,actor_source text,
 from_status text,to_status text,reason text,analyst_note text
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $feedback$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); current_revision timestamptz;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Feedback history access denied' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL OR (_before_created_at IS NULL) <> (_before_id IS NULL) THEN
   RAISE EXCEPTION 'Invalid feedback history revision or cursor' USING ERRCODE='22023';
 END IF;
 SELECT r.updated_at INTO current_revision
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
 WHERE r.id=_result_id AND r.organization_id=lab AND s.project_id=_project_id
   AND (public.is_admin(actor) OR public.has_role(actor,'qa_officer')
     OR public.result_department_role(r.parameter_config_id,true)
     OR (r.entered_by=actor AND public.result_department_role(r.parameter_config_id,false)));
 IF NOT FOUND THEN RAISE EXCEPTION 'Feedback history access denied' USING ERRCODE='42501'; END IF;
 IF current_revision IS DISTINCT FROM _expected_updated_at THEN
   RAISE EXCEPTION 'Result changed; reload feedback history' USING ERRCODE='40001';
 END IF;
 RETURN QUERY
 SELECT a.id,a.organization_id,_result_id,current_revision,a.created_at::timestamptz,
   e.kind,a.user_id,nullif(btrim(p.full_name),''),a.actor_source::text,
   a.previous_value->>'status',a.new_value->>'status',
   CASE WHEN e.kind IN ('rejected','reopened') THEN
     CASE WHEN e.kind='reopened' THEN a.new_value->>'revision_reason' ELSE a.new_value->>'rejection_reason' END
   END,
   CASE WHEN e.kind IN ('note_saved','resubmitted') THEN a.new_value->>'analyst_notes' END
 FROM public.audit_logs a
 LEFT JOIN public.profiles p ON p.id=a.user_id AND p.organization_id=lab
 CROSS JOIN LATERAL (SELECT CASE
   WHEN a.new_value->>'status'='draft' AND a.previous_value->>'status' IN ('pending_review','reviewed')
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL THEN 'rejected'
   WHEN a.new_value->>'status'='draft' AND a.previous_value->>'status'='approved'
     AND nullif(btrim(a.new_value->>'revision_reason'),'') IS NOT NULL THEN 'reopened'
   WHEN a.previous_value->>'status'='draft' AND a.new_value->>'status'='pending_review'
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL THEN 'resubmitted'
   WHEN a.previous_value->>'status'='draft' AND a.new_value->>'status'='draft'
     AND nullif(btrim(a.new_value->>'rejection_reason'),'') IS NOT NULL
     AND (a.previous_value->>'analyst_notes') IS DISTINCT FROM (a.new_value->>'analyst_notes') THEN 'note_saved'
 END AS kind) e
 WHERE a.organization_id=lab AND a.entity_type='results' AND a.entity_id=_result_id
   AND a.action='update' AND e.kind IS NOT NULL
   AND (_before_created_at IS NULL OR (a.created_at,a.id)<(_before_created_at,_before_id))
 ORDER BY a.created_at DESC,a.id DESC LIMIT 51;
END;
$feedback$;
REVOKE ALL ON FUNCTION public.result_feedback_history_for_actor(uuid,uuid,uuid,uuid,timestamptz,timestamptz,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.result_feedback_history_for_actor(uuid,uuid,uuid,uuid,timestamptz,timestamptz,uuid) TO authenticated;
