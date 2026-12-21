-- #34 VAL-07: block unexplained recorded warnings at independent QA approval.
-- Parent-project locks serialize flag creation and result transitions. Validate
-- the exact statement transition rows once, not once per result (REV-15).
-- An exception rolls back the entire update, including any other trigger work.
CREATE FUNCTION public.guard_qa_warning_disposition() RETURNS trigger
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $guard$
DECLARE lab uuid;
BEGIN
 IF NOT EXISTS (
   SELECT 1 FROM warning_new n LEFT JOIN warning_old o ON o.id=n.id
   WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status
 ) THEN RETURN NULL; END IF;
 IF auth.uid() IS NULL AND session_user IN ('postgres','supabase_admin')
   AND current_setting('role',true) IN ('none','postgres','supabase_admin') THEN
   RETURN NULL;
 END IF;
 lab:=public.get_my_org_id();
 IF auth.uid() IS NULL OR lab IS NULL OR EXISTS (
   SELECT 1 FROM warning_new n LEFT JOIN warning_old o ON o.id=n.id
   WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status
     AND (o.id IS NULL OR o.organization_id IS DISTINCT FROM lab
          OR n.organization_id IS DISTINCT FROM lab)
 ) THEN
   RAISE EXCEPTION 'Authorized laboratory result required for warning disposition' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation') <> 'read committed' THEN
   RAISE EXCEPTION 'Approval requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF EXISTS (
   SELECT 1 FROM warning_new n JOIN warning_old o ON o.id=n.id
   JOIN public.validation_errors v ON v.organization_id=o.organization_id AND v.result_id=o.id
   WHERE o.status='reviewed' AND n.status='approved'
     AND v.severity='warning' AND v.resolved IS NOT TRUE
     AND NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(CASE
         WHEN jsonb_typeof(o.submission_warning_explanation->'flags')='array'
         THEN o.submission_warning_explanation->'flags' ELSE '[]'::jsonb END) AS x(flag)
       WHERE x.flag->>'id'=v.id::text
         AND x.flag->>'code'=v.error_code
         AND x.flag->>'message'=v.message
     )
 ) THEN
   RAISE EXCEPTION 'Unexplained recorded warnings require QA disposition before approval' USING ERRCODE='23514';
 END IF;
 RETURN NULL;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_qa_warning_disposition() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER aaa_guard_qa_warning_disposition AFTER UPDATE ON public.results
 REFERENCING OLD TABLE AS warning_old NEW TABLE AS warning_new
 FOR EACH STATEMENT EXECUTE FUNCTION public.guard_qa_warning_disposition();
