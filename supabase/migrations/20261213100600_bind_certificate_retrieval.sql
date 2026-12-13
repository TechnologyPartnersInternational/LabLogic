-- #40/#9: bind immutable artifact retrieval to the actor and laboratory
-- that initiated the UI action. Reuse the existing department/role guard.
CREATE FUNCTION public.get_issued_certificate_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_version integer DEFAULT NULL
) RETURNS text LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $cert$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); artifact text;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Certificate retrieval identity changed' USING ERRCODE='42501';
 END IF;
 artifact:=public.get_issued_certificate_version(_project_id,_version);
 IF artifact IS NULL THEN RETURN NULL; END IF;
 RETURN (artifact::jsonb||jsonb_build_object('retrieved_by',actor,
   'organization_id',lab,'project_id',_project_id))::text;
END;
$cert$;
REVOKE ALL ON FUNCTION public.get_issued_certificate_for_actor(uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_issued_certificate_for_actor(uuid,uuid,uuid,integer) TO authenticated;
