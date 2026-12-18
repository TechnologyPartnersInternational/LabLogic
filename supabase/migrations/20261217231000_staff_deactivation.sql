-- #16 ROLE-14: suspend laboratory access without deleting staff identities or analytical evidence.
-- The Auth hook is enabled in the disposable local stack; hosted activation is a separate release gate.
ALTER TABLE public.profiles
  ADD COLUMN deactivated_at timestamptz,
  ADD COLUMN deactivated_by uuid,
  ADD CONSTRAINT profiles_deactivation_pair CHECK ((deactivated_at IS NULL) = (deactivated_by IS NULL));

CREATE OR REPLACE FUNCTION public.get_my_org_id()
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $$
 SELECT p.organization_id FROM public.profiles p WHERE p.id=auth.uid() AND p.deactivated_at IS NULL
$$;
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid,_role public.lab_role)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $$
 SELECT EXISTS (
  SELECT 1 FROM public.user_roles ur JOIN public.profiles p ON p.id=ur.user_id
  WHERE ur.user_id=_user_id AND ur.role=_role AND ur.organization_id=p.organization_id
    AND p.deactivated_at IS NULL
 )
$$;

-- Preserve own profile read for a clear suspended-session screen, but no self-service
-- status changes, identity changes or laboratory transfer of a suspended account.
CREATE FUNCTION public.guard_staff_deactivation_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $$
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.deactivated_at IS NOT NULL AND current_user IN ('authenticated','anon','service_role') THEN
     RAISE EXCEPTION 'Staff access status is administrator-controlled' USING ERRCODE='42501';
   END IF;
 ELSE
   IF OLD.deactivated_at IS NOT NULL AND
      ROW(NEW.id,NEW.organization_id,NEW.deactivated_at,NEW.deactivated_by)
      IS DISTINCT FROM ROW(OLD.id,OLD.organization_id,OLD.deactivated_at,OLD.deactivated_by) THEN
     RAISE EXCEPTION 'Suspended staff cannot be transferred or reactivated through this workflow' USING ERRCODE='42501';
   END IF;
   IF ROW(NEW.deactivated_at,NEW.deactivated_by) IS DISTINCT FROM ROW(OLD.deactivated_at,OLD.deactivated_by)
      AND current_user IN ('authenticated','anon','service_role') THEN
     RAISE EXCEPTION 'Staff access status is administrator-controlled' USING ERRCODE='42501';
   END IF;
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_staff_deactivation_fields() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_staff_deactivation_fields BEFORE INSERT OR UPDATE ON public.profiles
 FOR EACH ROW EXECUTE FUNCTION public.guard_staff_deactivation_fields();
CREATE POLICY "Active staff update own profile" ON public.profiles AS RESTRICTIVE
 FOR UPDATE TO authenticated USING (deactivated_at IS NULL) WITH CHECK (deactivated_at IS NULL);

-- Serialize role assignment with the target profile's suspension. This also blocks
-- re-granting a role via an old invitation, not merely through the staff UI.
CREATE FUNCTION public.guard_suspended_staff_assignment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE suspended_at timestamptz;
BEGIN
 SELECT p.deactivated_at INTO suspended_at FROM public.profiles p WHERE p.id=NEW.user_id FOR SHARE;
 IF suspended_at IS NOT NULL THEN
   RAISE EXCEPTION 'Suspended staff cannot receive roles' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_suspended_staff_assignment() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_suspended_staff_assignment BEFORE INSERT OR UPDATE ON public.user_roles
 FOR EACH ROW EXECUTE FUNCTION public.guard_suspended_staff_assignment();

-- Storage has historical owner/profile policies independent of get_my_org_id.
CREATE FUNCTION public.staff_session_allowed()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $$
 SELECT auth.uid() IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.deactivated_at IS NOT NULL
 )
$$;
REVOKE ALL ON FUNCTION public.staff_session_allowed() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.staff_session_allowed() TO authenticated;
CREATE POLICY "Active staff storage access" ON storage.objects AS RESTRICTIVE
 FOR ALL TO authenticated USING ((SELECT public.staff_session_allowed()))
 WITH CHECK ((SELECT public.staff_session_allowed()));

CREATE FUNCTION public.deactivate_laboratory_staff(
 _expected_actor uuid,_expected_lab uuid,_staff_id uuid,_reason text
) RETURNS timestamptz LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); target public.profiles%ROWTYPE; ended timestamptz;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
    OR lab IS DISTINCT FROM _expected_lab OR NOT public.is_admin(actor) THEN
   RAISE EXCEPTION 'Laboratory administrator access required' USING ERRCODE='42501';
 END IF;
 IF _staff_id IS NULL OR _staff_id=actor THEN
   RAISE EXCEPTION 'Ask another laboratory administrator to deactivate your account' USING ERRCODE='22023';
 END IF;
 IF _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'A reason for deactivation is required (1–500 characters)' USING ERRCODE='22023';
 END IF;
 IF pg_catalog.current_setting('transaction_isolation') <> 'read committed' THEN
   RAISE EXCEPTION 'Staff deactivation requires a current laboratory assignment check' USING ERRCODE='LL016';
 END IF;
 -- Same lock as last-admin role removal. Recheck caller after acquiring it:
 -- two administrators cannot concurrently suspend each other.
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('lablogic:last-admin:'||lab::text,0));
 IF public.get_my_org_id() IS DISTINCT FROM lab OR NOT public.is_admin(actor) THEN
   RAISE EXCEPTION 'Laboratory administrator access required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO target FROM public.profiles p WHERE p.id=_staff_id AND p.organization_id=lab FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Staff member unavailable in this laboratory' USING ERRCODE='42501'; END IF;
 IF target.deactivated_at IS NOT NULL THEN
   RAISE EXCEPTION 'Staff member is already deactivated; refresh the staff register' USING ERRCODE='PT409';
 END IF;
 -- Do not silently suspend an account with inconsistent cross-laboratory grants.
 IF EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id=_staff_id
       AND ur.organization_id IS NOT NULL AND ur.organization_id<>lab) THEN
   RAISE EXCEPTION 'Staff membership requires an administrator review before deactivation' USING ERRCODE='PT409';
 END IF;
 -- Role deletions are audited and independently guarded against last-admin removal.
 DELETE FROM public.user_roles WHERE user_id=_staff_id AND organization_id=lab;
 ended:=clock_timestamp();
 UPDATE public.profiles SET deactivated_at=ended,deactivated_by=actor WHERE id=_staff_id;
 INSERT INTO public.audit_logs(entity_type,entity_id,action,user_id,actor_source,organization_id,previous_value,new_value,reason)
 VALUES('staff_access',_staff_id,'update',actor,'authenticated',lab,
        jsonb_build_object('active',true),jsonb_build_object('active',false,'deactivated_at',ended,'deactivated_by',actor),btrim(_reason));
 RETURN ended;
END;
$$;
REVOKE ALL ON FUNCTION public.deactivate_laboratory_staff(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.deactivate_laboratory_staff(uuid,uuid,uuid,text) TO authenticated;

-- Supabase Auth token hook: reject fresh password/OTP/recovery sign-ins and token
-- renewal for suspended staff. No auth.users edits, session-table coupling or
-- cross-laboratory transfer policy. Existing JWTs lose database scope independently.
CREATE FUNCTION public.staff_access_token_hook(event jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $$
BEGIN
 IF EXISTS (SELECT 1 FROM public.profiles p
            WHERE p.id=(event->>'user_id')::uuid AND p.deactivated_at IS NOT NULL) THEN
   RETURN jsonb_build_object('error',jsonb_build_object('http_code',403,'message','Sign-in is not available for this account'));
 END IF;
 RETURN event;
END;
$$;
GRANT USAGE ON SCHEMA public TO supabase_auth_admin;
GRANT SELECT(id,deactivated_at) ON public.profiles TO supabase_auth_admin;
CREATE POLICY "Auth hook reads staff status" ON public.profiles
 FOR SELECT TO supabase_auth_admin USING (true);
REVOKE ALL ON FUNCTION public.staff_access_token_hook(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.staff_access_token_hook(jsonb) TO supabase_auth_admin;
