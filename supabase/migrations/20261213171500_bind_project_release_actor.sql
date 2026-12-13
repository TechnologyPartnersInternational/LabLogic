-- Bind a release confirmation to the intended user and laboratory (#38/#9).
-- Preserve the existing release procedure, authorization and transaction.
CREATE FUNCTION public.release_project_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_release_notes text DEFAULT NULL
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $bind$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Release identity changed' USING ERRCODE='42501';
 END IF;
 PERFORM public.release_project(_project_id,_release_notes);
END;
$bind$;
REVOKE ALL ON FUNCTION public.release_project_for_actor(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.release_project_for_actor(uuid,uuid,uuid,text) TO authenticated;
