-- #34 VAL-07: an unexplained warning added after analyst submission cannot
-- silently enter the final approved record. Previously explained warnings
-- remain eligible for independent review/QA; info notices are not blockers.
-- This does not assert scientific QC acceptance or introduce numerical limits.
-- Existing parent-project locks serialize flag creation and result transitions.
CREATE FUNCTION public.guard_qa_warning_disposition() RETURNS trigger
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $guard$
DECLARE explained jsonb;
BEGIN
 IF OLD.status IS DISTINCT FROM 'reviewed' OR NEW.status IS DISTINCT FROM 'approved' THEN
   RETURN NEW;
 END IF;
 IF auth.uid() IS NULL AND session_user IN ('postgres','supabase_admin')
   AND current_setting('role',true) IN ('none','postgres','supabase_admin') THEN
   RETURN NEW;
 END IF;
 IF auth.uid() IS NULL OR public.get_my_org_id() IS DISTINCT FROM OLD.organization_id THEN
   RAISE EXCEPTION 'Authorized laboratory result required for warning disposition' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation') <> 'read committed' THEN
   RAISE EXCEPTION 'Approval requires read committed isolation' USING ERRCODE='25001';
 END IF;
 explained:=CASE WHEN jsonb_typeof(OLD.submission_warning_explanation->'flags')='array'
   THEN OLD.submission_warning_explanation->'flags' ELSE '[]'::jsonb END;
 IF EXISTS (
   SELECT 1 FROM public.validation_errors v
   WHERE v.organization_id=OLD.organization_id AND v.result_id=OLD.id
     AND v.severity='warning' AND v.resolved IS NOT TRUE
     AND NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(explained) AS x(flag)
       WHERE x.flag->>'id'=v.id::text
         AND x.flag->>'code'=v.error_code
         AND x.flag->>'message'=v.message
     )
 ) THEN
   RAISE EXCEPTION 'Unexplained recorded warnings require QA disposition before approval' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_qa_warning_disposition() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zzzzzzzz_guard_qa_warning_disposition BEFORE UPDATE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.guard_qa_warning_disposition();
