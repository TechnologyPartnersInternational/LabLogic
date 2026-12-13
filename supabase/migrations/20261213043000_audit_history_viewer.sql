-- LL-07 #41 DATA-01: read-only, tenant-bound QA/admin audit history.
-- Use a stable keyset cursor, not offsets, so newer events cannot shift older pages.
-- Keep RLS authoritative: no definer privileges and no client-selected tenant.
-- Snapshots are returned as text to avoid browser rounding of database numerics.
CREATE FUNCTION public.read_audit_page(
 _expected_actor uuid,_expected_lab uuid,
 _entity_type text DEFAULT NULL,_entity_id uuid DEFAULT NULL,
 _before_created_at timestamptz DEFAULT NULL,_before_id uuid DEFAULT NULL
) RETURNS TABLE(
 id uuid,organization_id uuid,created_at timestamptz,entity_type text,entity_id uuid,
 action text,user_id uuid,actor_source text,actor_name text,reason text,
 previous_text text,new_text text
) LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
    OR lab IS DISTINCT FROM _expected_lab OR NOT coalesce(
      public.is_admin(actor) OR public.has_role(actor,'qa_officer'::public.lab_role),false
    ) THEN
   RAISE EXCEPTION 'Laboratory audit access required' USING ERRCODE='42501';
 END IF;
 IF (_before_created_at IS NULL) <> (_before_id IS NULL)
    OR (_entity_type IS NOT NULL AND (length(_entity_type)>100 OR btrim(_entity_type)='')) THEN
   RAISE EXCEPTION 'Invalid audit history filter or cursor' USING ERRCODE='22023';
 END IF;
 RETURN QUERY
 SELECT a.id,a.organization_id,a.created_at::timestamptz,a.entity_type::text,a.entity_id,
   a.action::text,a.user_id,a.actor_source::text,p.full_name::text,a.reason::text,
   a.previous_value::text,a.new_value::text
 FROM public.audit_logs a LEFT JOIN public.profiles p
   ON p.id=a.user_id AND p.organization_id=lab
 WHERE a.organization_id=lab
   AND (_entity_type IS NULL OR a.entity_type=_entity_type)
   AND (_entity_id IS NULL OR a.entity_id=_entity_id)
   AND (_before_created_at IS NULL OR (a.created_at,a.id)<(_before_created_at,_before_id))
 ORDER BY a.created_at DESC,a.id DESC LIMIT 51;
END;
$$;
REVOKE ALL ON FUNCTION public.read_audit_page(uuid,uuid,text,uuid,timestamptz,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_audit_page(uuid,uuid,text,uuid,timestamptz,uuid) TO authenticated;
