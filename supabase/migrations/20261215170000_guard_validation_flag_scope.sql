-- #9/#15/#34/#41: bind recorded flag creation to an authorized, unreleased
-- laboratory result. Preserve historical rows; the prior resolution guard
-- and audit trigger still apply. No new scientific rules or automatic flags.
CREATE FUNCTION public.guard_validation_flag_scope()
RETURNS trigger LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $guard$
DECLARE
 actor uuid:=auth.uid();
 lab uuid:=public.get_my_org_id();
 parent_id uuid;
BEGIN
 -- Trusted offline database sessions may seed historical fixtures. An API
 -- session, including an unauthenticated service role, is not such a session.
 IF actor IS NULL THEN
   IF session_user IN ('postgres','supabase_admin')
      AND current_setting('role',true) IN ('none','postgres','supabase_admin') THEN
     RETURN NEW;
   END IF;
   RAISE EXCEPTION 'Authorized laboratory result required for recorded flag' USING ERRCODE='42501';
 END IF;
 IF lab IS NULL OR NEW.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Authorized laboratory result required for recorded flag' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Recorded flag creation requires read committed isolation' USING ERRCODE='25001';
 END IF;
 -- Check role and tenant before acquiring a lock. Foreign and unknown result
 -- identifiers produce the same denial.
 SELECT s.project_id INTO parent_id
 FROM public.results r
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
 WHERE r.id=NEW.result_id AND r.organization_id=lab
 AND (public.is_admin(actor) OR public.has_role(actor,'qa_officer')
      OR public.result_department_role(r.parameter_config_id,true)
      OR (r.entered_by=actor AND public.result_department_role(r.parameter_config_id,false)));
 IF NOT FOUND THEN
   RAISE EXCEPTION 'Authorized laboratory result required for recorded flag' USING ERRCODE='42501';
 END IF;
 -- Serialize with analytical writes, QA acknowledgement and project release.
 PERFORM 1 FROM public.projects p WHERE p.id=parent_id AND p.organization_id=lab
   AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL
 FOR NO KEY UPDATE;
 IF NOT FOUND THEN
   RAISE EXCEPTION 'Authorized laboratory result required for recorded flag' USING ERRCODE='42501';
 END IF;
 -- Recheck child identity and authorization after acquiring the parent lock.
 IF NOT EXISTS (
   SELECT 1 FROM public.results r
   JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=lab
   WHERE r.id=NEW.result_id AND r.organization_id=lab
     AND s.project_id=parent_id AND s.status<>'released'
     AND (public.is_admin(actor) OR public.has_role(actor,'qa_officer')
          OR public.result_department_role(r.parameter_config_id,true)
          OR (r.entered_by=actor AND public.result_department_role(r.parameter_config_id,false)))
 ) THEN
   RAISE EXCEPTION 'Authorized laboratory result required for recorded flag' USING ERRCODE='42501';
 END IF;
 NEW.created_at:=clock_timestamp();
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_validation_flag_scope() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_validation_flag_scope BEFORE INSERT ON public.validation_errors
 FOR EACH ROW EXECUTE FUNCTION public.guard_validation_flag_scope();
