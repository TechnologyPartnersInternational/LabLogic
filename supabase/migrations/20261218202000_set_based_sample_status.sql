-- Derive sample state once per affected sample after a result UPDATE statement.
-- Retain the existing per-row INSERT/DELETE semantics and all result workflow,
-- evidence, audit, notification and parent project locking triggers.
CREATE FUNCTION public.derive_sample_status_from_result_updates()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE lab uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM result_updates) THEN
   RETURN NULL;
 END IF;
 lab:=public.get_my_org_id();
 IF lab IS NULL OR EXISTS (SELECT 1 FROM result_updates u WHERE u.organization_id IS DISTINCT FROM lab) THEN
   RAISE EXCEPTION 'Laboratory sample access required' USING ERRCODE='42501';
 END IF;

 WITH affected AS (
   SELECT DISTINCT u.sample_id FROM result_updates u
 ), totals AS (
   SELECT s.id, s.status,
     count(r.id) AS total,
     count(r.id) FILTER (WHERE r.organization_id=lab AND r.status='approved'
       AND nullif(btrim(r.entered_value),'') IS NOT NULL
       AND r.entered_by IS NOT NULL AND r.reviewed_by IS NOT NULL AND r.reviewed_at IS NOT NULL
       AND r.approved_by IS NOT NULL AND r.approved_at IS NOT NULL
       AND r.entered_by<>r.reviewed_by AND r.entered_by<>r.approved_by AND r.reviewed_by<>r.approved_by) AS approved,
     count(r.id) FILTER (WHERE r.status<>'draft' OR nullif(btrim(r.entered_value),'') IS NOT NULL OR r.canonical_value IS NOT NULL) AS started
   FROM affected a JOIN public.samples s ON s.id=a.sample_id
   LEFT JOIN public.results r ON r.sample_id=s.id
   WHERE s.organization_id=lab AND s.status<>'released'
   GROUP BY s.id,s.status
 ), derived AS (
   SELECT id,CASE
     WHEN total>0 AND approved=total THEN 'completed'::public.sample_status
     WHEN started>0 OR status IN ('in_progress','completed') THEN 'in_progress'::public.sample_status
     ELSE 'received'::public.sample_status
   END AS next_status
   FROM totals
 )
 UPDATE public.samples s SET status=d.next_status
 FROM derived d
 WHERE s.id=d.id AND s.organization_id=lab AND s.status<>'released' AND s.status<>d.next_status;
 RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public.derive_sample_status_from_result_updates() FROM PUBLIC,anon,authenticated,service_role;

DROP TRIGGER derive_sample_status_from_results ON public.results;
CREATE TRIGGER derive_sample_status_from_results
 AFTER INSERT OR DELETE ON public.results FOR EACH ROW
 EXECUTE FUNCTION public.derive_sample_status_from_results();
CREATE TRIGGER derive_sample_status_from_result_updates
 AFTER UPDATE ON public.results REFERENCING NEW TABLE AS result_updates
 FOR EACH STATEMENT EXECUTE FUNCTION public.derive_sample_status_from_result_updates();
