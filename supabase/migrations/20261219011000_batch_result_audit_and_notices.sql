-- #35/#41/#8: the authenticated 4,000-result request still timed out at
-- 8 seconds (CI 50415748265). The rollback-only profile measured 716ms
-- for individual audit writes and 698ms for individual notification writes
-- in the direct supervisor UPDATE. Batch their SQL, not their evidence:
-- one immutable audit row per changed result and the same addressed notices
-- per result, in the same transaction. All BEFORE guards, row locks, RLS,
-- independent approval snapshots and offline audit/notification behavior stay.
CREATE FUNCTION public.audit_authenticated_result_updates()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $audit$
DECLARE actor_id uuid; source text;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM audited_result_new) THEN RETURN NULL; END IF;
 -- The authenticated workflow guard prohibits changing result identity.
 -- Refuse rather than silently omit evidence if that invariant is broken.
 IF EXISTS (SELECT 1 FROM audited_result_old o FULL JOIN audited_result_new n USING(id)
   WHERE o.id IS NULL OR n.id IS NULL) THEN
   RAISE EXCEPTION 'Result audit identity must be immutable' USING ERRCODE='42501';
 END IF;
 SELECT p.id INTO actor_id FROM public.profiles p WHERE p.id=auth.uid();
 source:=CASE WHEN auth.role()='service_role' THEN 'service_role'
   WHEN actor_id IS NOT NULL THEN 'authenticated' ELSE 'unattributed' END;
 WITH changed AS MATERIALIZED (
   SELECT o.id,o.organization_id AS old_org,n.organization_id AS new_org,
          to_jsonb(o) AS old_row,to_jsonb(n) AS new_row
   FROM audited_result_old o JOIN audited_result_new n USING(id)
 )
 INSERT INTO public.audit_logs(entity_type,entity_id,action,user_id,actor_source,organization_id,previous_value,new_value)
 SELECT 'results',id,'update',actor_id,source,new_org,old_row,new_row
 FROM changed WHERE old_org IS NOT DISTINCT FROM new_org AND old_row IS DISTINCT FROM new_row
 UNION ALL
 SELECT 'results',id,'delete',actor_id,source,old_org,old_row,NULL::jsonb
 FROM changed WHERE old_org IS DISTINCT FROM new_org
 UNION ALL
 SELECT 'results',id,'create',actor_id,source,new_org,NULL::jsonb,new_row
 FROM changed WHERE old_org IS DISTINCT FROM new_org;
 RETURN NULL;
END;
$audit$;
REVOKE ALL ON FUNCTION public.audit_authenticated_result_updates() FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER audit_results_changes ON public.results;
CREATE TRIGGER audit_results_changes AFTER INSERT OR DELETE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.log_audit_change();
CREATE TRIGGER audit_results_offline_update AFTER UPDATE ON public.results
 FOR EACH ROW WHEN (auth.uid() IS NULL) EXECUTE FUNCTION public.log_audit_change();
CREATE TRIGGER audit_authenticated_result_updates AFTER UPDATE ON public.results
 REFERENCING OLD TABLE AS audited_result_old NEW TABLE AS audited_result_new
 FOR EACH STATEMENT EXECUTE FUNCTION public.audit_authenticated_result_updates();

CREATE FUNCTION public.notify_authenticated_result_updates()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $notice$
BEGIN
 IF auth.uid() IS NULL THEN RETURN NULL; END IF;
 -- Source-row organization and all catalogue joins remain explicit.
 -- DISTINCT is applied only to role-derived recipients, just as in the
 -- old row trigger; do not collapse notifications across different results.
 WITH changed AS MATERIALIZED (
   SELECT n.id,n.organization_id AS lab,n.entered_by,n.reviewed_by,n.approved_by,n.rejected_by,
     n.rejection_reason,o.status AS old_status,n.status AS new_status,
     s.sample_id AS sample_label,p.code AS project_code,a.department_id AS dept,a.lab_section AS section
   FROM notified_result_old o JOIN notified_result_new n USING(id)
   JOIN public.samples s ON s.id=n.sample_id AND s.organization_id=n.organization_id
   JOIN public.projects p ON p.id=s.project_id AND p.organization_id=n.organization_id
   JOIN public.parameter_configs c ON c.id=n.parameter_config_id AND c.organization_id=n.organization_id
   JOIN public.parameters a ON a.id=c.parameter_id AND a.organization_id=n.organization_id
   WHERE o.status IS DISTINCT FROM n.status
 ), role_notices AS (
   SELECT DISTINCT ur.user_id,'Result awaiting review'::text AS title,
     'Sample '||c.sample_label||' in project '||c.project_code||' is awaiting review.' AS message,
     'info'::text AS kind,c.entered_by AS source_id,c.id,'/review'::text AS link,c.lab
   FROM changed c JOIN public.user_roles ur ON ur.organization_id=c.lab AND ur.role='lab_supervisor'
   JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='draft' AND c.new_status='pending_review'
     AND ur.user_id IS DISTINCT FROM c.entered_by
     AND ((c.dept IS NOT NULL AND ur.department_id=c.dept)
       OR (c.dept IS NULL AND ur.department_id IS NULL AND ur.lab_section=c.section))
   UNION ALL
   SELECT DISTINCT ur.user_id,'Result awaiting QA approval',
     'Sample '||c.sample_label||' in project '||c.project_code||' is awaiting QA approval.',
     'info',c.reviewed_by,c.id,'/review',c.lab
   FROM changed c JOIN public.user_roles ur ON ur.organization_id=c.lab AND ur.role='qa_officer'
   JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='pending_review' AND c.new_status='reviewed'
     AND ur.user_id IS DISTINCT FROM c.entered_by AND ur.user_id IS DISTINCT FROM c.reviewed_by
   UNION ALL
   SELECT DISTINCT ur.user_id,'Result Approved',
     'Result for sample '||c.sample_label||' in project '||c.project_code||' has been approved.',
     'success',c.approved_by,c.id,'/reports',c.lab
   FROM changed c JOIN public.user_roles ur ON ur.organization_id=c.lab AND ur.role='admin'
   JOIN public.profiles u ON u.id=ur.user_id AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='reviewed' AND c.new_status='approved'
     AND ur.user_id IS DISTINCT FROM c.approved_by AND ur.user_id IS DISTINCT FROM c.entered_by
 ), owner_notices AS (
   SELECT u.id AS user_id,'Result Reviewed'::text AS title,
     'Your result for sample '||c.sample_label||' has been reviewed.' AS message,
     'info'::text AS kind,c.reviewed_by AS source_id,c.id,'/results'::text AS link,c.lab
   FROM changed c JOIN public.profiles u ON u.id=c.entered_by AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='pending_review' AND c.new_status='reviewed'
   UNION ALL
   SELECT u.id,'Result Approved','Your result for sample '||c.sample_label||' has been approved.',
     'success',c.approved_by,c.id,'/results',c.lab
   FROM changed c JOIN public.profiles u ON u.id=c.entered_by AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE c.old_status='reviewed' AND c.new_status='approved'
   UNION ALL
   SELECT u.id,'Result returned for correction','Your result for sample '||c.sample_label||
     ' was returned. Reason: '||coalesce(c.rejection_reason,'No reason provided'),
     'error',c.rejected_by,c.id,'/results',c.lab
   FROM changed c JOIN public.profiles u ON u.id=c.entered_by AND u.organization_id=c.lab AND u.deactivated_at IS NULL
   WHERE (c.new_status='draft' AND c.old_status IN ('pending_review','reviewed','approved') AND c.rejected_by IS NOT NULL)
      OR (c.new_status='rejected' AND c.old_status<>'rejected')
 )
 INSERT INTO public.notifications(user_id,title,message,type,source_user_id,entity_type,entity_id,link,organization_id)
 SELECT user_id,title,message,kind,source_id,'result',id,link,lab FROM role_notices
 UNION ALL
 SELECT user_id,title,message,kind,source_id,'result',id,link,lab FROM owner_notices;
 RETURN NULL;
END;
$notice$;
REVOKE ALL ON FUNCTION public.notify_authenticated_result_updates() FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER on_result_status_change ON public.results;
CREATE TRIGGER on_result_status_change AFTER UPDATE ON public.results
 FOR EACH ROW WHEN (auth.uid() IS NULL AND OLD.status IS DISTINCT FROM NEW.status)
 EXECUTE FUNCTION public.notify_result_status_change();
CREATE TRIGGER notify_authenticated_result_updates AFTER UPDATE ON public.results
 REFERENCING OLD TABLE AS notified_result_old NEW TABLE AS notified_result_new
 FOR EACH STATEMENT EXECUTE FUNCTION public.notify_authenticated_result_updates();
