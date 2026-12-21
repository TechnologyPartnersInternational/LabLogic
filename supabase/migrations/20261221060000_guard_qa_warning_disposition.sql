-- #34 VAL-07: block unexplained recorded warnings at independent QA approval.
-- Parent-project locks serialize flag creation and result transitions. Validate
-- the exact statement transition rows once, not once per result (REV-15).
-- An exception rolls back the entire update, including any other trigger work.
CREATE FUNCTION public.guard_qa_warning_disposition() RETURNS trigger
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $guard$
DECLARE lab uuid;
BEGIN
 -- Transition relations lack column statistics. Joining two 4,000-row
 -- transition tables can produce a quadratic nested-loop plan. Set
 -- differences/intersections compare primary keys without pairwise scans.
 IF NOT EXISTS (SELECT 1 FROM warning_new WHERE status='approved') THEN
   RETURN NULL;
 END IF;
 IF NOT EXISTS (
   SELECT id FROM warning_new WHERE status='approved'
   EXCEPT
   SELECT id FROM warning_old WHERE status='approved'
 ) THEN RETURN NULL; END IF;
 IF auth.uid() IS NULL AND session_user IN ('postgres','supabase_admin')
   AND current_setting('role',true) IN ('none','postgres','supabase_admin') THEN
   RETURN NULL;
 END IF;
 lab:=public.get_my_org_id();
 IF auth.uid() IS NULL OR lab IS NULL OR EXISTS (
   WITH changed AS MATERIALIZED (
     SELECT id FROM warning_new WHERE status='approved'
     EXCEPT
     SELECT id FROM warning_old WHERE status='approved'
   ), authorized AS (
     SELECT id FROM warning_new WHERE organization_id=lab
     INTERSECT
     SELECT id FROM warning_old WHERE organization_id=lab
   )
   SELECT id FROM changed
   EXCEPT
   SELECT id FROM authorized
 ) THEN
   RAISE EXCEPTION 'Authorized laboratory result required for warning disposition' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation') <> 'read committed' THEN
   RAISE EXCEPTION 'Approval requires read committed isolation' USING ERRCODE='25001';
 END IF;
 -- Filter to actual unresolved warnings on reviewed-to-approved IDs
 -- before accessing explanation JSON. No explanation join is required
 -- for an ordinary bulk approval with no applicable recorded warnings.
 IF EXISTS (
   WITH approved_ids AS MATERIALIZED (
     SELECT id FROM warning_new WHERE status='approved'
     INTERSECT
     SELECT id FROM warning_old WHERE status='reviewed'
   ), candidates AS MATERIALIZED (
     SELECT v.id,v.result_id,v.error_code,v.message
     FROM public.validation_errors v
     WHERE v.organization_id=lab
       AND v.severity='warning' AND v.resolved IS NOT TRUE
       AND v.result_id IN (SELECT id FROM approved_ids)
   )
   SELECT 1 FROM candidates v JOIN warning_old o ON o.id=v.result_id
   WHERE NOT EXISTS (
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
