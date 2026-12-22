-- #46 / owner decision 19: project-specific, reasoned, name-only disclosure.
-- The underlying clients table remains protected by the independent RLS
-- boundary. No contact details or commercial fields are returned here.
ALTER TABLE public.projects
 ADD COLUMN analyst_client_name_visible boolean NOT NULL DEFAULT false;

CREATE FUNCTION public.guard_project_client_name_visibility()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.analyst_client_name_visible AND current_user IN ('authenticated','anon','service_role') THEN
     RAISE EXCEPTION 'Use the authorized project client-name disclosure action' USING ERRCODE='42501';
   END IF;
 ELSE
   IF NEW.analyst_client_name_visible IS DISTINCT FROM OLD.analyst_client_name_visible
       AND current_user IN ('authenticated','anon','service_role') THEN
     RAISE EXCEPTION 'Use the authorized project client-name disclosure action' USING ERRCODE='42501';
   END IF;
   -- A grant belongs to the approved client/project pair, not its successor.
   IF NEW.client_id IS DISTINCT FROM OLD.client_id OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
      OR (OLD.status='active' AND NEW.status IS DISTINCT FROM OLD.status) THEN
     NEW.analyst_client_name_visible:=false;
   END IF;
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_project_client_name_visibility() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_project_client_name_visibility BEFORE INSERT OR UPDATE ON public.projects
 FOR EACH ROW EXECUTE FUNCTION public.guard_project_client_name_visibility();

CREATE FUNCTION public.set_project_client_name_visibility_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_expected_client uuid,
 _expected_updated_at timestamptz,_expected_visible boolean,_visible boolean,_reason text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); p public.projects%ROWTYPE;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
    OR lab IS DISTINCT FROM _expected_lab OR NOT public.is_admin(actor) THEN
   RAISE EXCEPTION 'Laboratory administrator access required' USING ERRCODE='42501';
 END IF;
 IF _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 1 AND 500
    OR _visible IS NULL OR _expected_visible IS NULL OR _visible=_expected_visible THEN
   RAISE EXCEPTION 'A disclosure change and an operational reason are required' USING ERRCODE='22023';
 END IF;
 SELECT * INTO p FROM public.projects WHERE id=_project_id AND organization_id=lab FOR UPDATE;
 IF NOT FOUND OR public.get_my_org_id() IS DISTINCT FROM lab OR NOT public.is_admin(actor) THEN
   RAISE EXCEPTION 'Project unavailable to this laboratory administrator' USING ERRCODE='42501';
 END IF;
 IF p.client_id IS DISTINCT FROM _expected_client OR p.updated_at IS DISTINCT FROM _expected_updated_at
    OR p.analyst_client_name_visible IS DISTINCT FROM _expected_visible THEN
   RAISE EXCEPTION 'Project disclosure state has changed; refresh before saving' USING ERRCODE='PT409';
 END IF;
 IF _visible AND (p.status IS DISTINCT FROM 'active' OR NOT EXISTS (
    SELECT 1 FROM public.clients c WHERE c.id=p.client_id AND c.organization_id=lab
 )) THEN
   RAISE EXCEPTION 'Disclosure requires an active project and a laboratory client' USING ERRCODE='22023';
 END IF;
 UPDATE public.projects SET analyst_client_name_visible=_visible WHERE id=p.id AND organization_id=lab;
 INSERT INTO public.audit_logs(entity_type,entity_id,action,user_id,actor_source,organization_id,previous_value,new_value,reason)
 VALUES('project_client_visibility',p.id,'update',actor,'authenticated',lab,
        jsonb_build_object('visible',p.analyst_client_name_visible),
        jsonb_build_object('visible',_visible),btrim(_reason));
 RETURN _visible;
END;
$$;
REVOKE ALL ON FUNCTION public.set_project_client_name_visibility_for_actor(uuid,uuid,uuid,uuid,timestamptz,boolean,boolean,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.set_project_client_name_visibility_for_actor(uuid,uuid,uuid,uuid,timestamptz,boolean,boolean,text)
 TO authenticated;

CREATE FUNCTION public.get_operational_client_name_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT c.name
 FROM public.projects p JOIN public.clients c ON c.id=p.client_id AND c.organization_id=p.organization_id
 WHERE auth.uid() IS NOT NULL AND auth.uid()=_expected_actor AND public.get_my_org_id()=_expected_lab
   AND p.id=_project_id AND p.organization_id=_expected_lab AND p.status='active'
   AND p.analyst_client_name_visible
   AND EXISTS (
     SELECT 1 FROM public.samples s JOIN public.results r
       ON r.sample_id=s.id AND r.organization_id=s.organization_id
     WHERE s.project_id=p.id AND s.organization_id=p.organization_id
       AND s.status::text NOT IN ('cancelled','released')
       AND public.result_department_role(r.parameter_config_id,false)
   )
$$;
REVOKE ALL ON FUNCTION public.get_operational_client_name_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_operational_client_name_for_actor(uuid,uuid,uuid) TO authenticated;
