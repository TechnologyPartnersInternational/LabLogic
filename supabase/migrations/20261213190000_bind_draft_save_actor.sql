-- #27/#28/#9: bind the atomic draft save request to the identity that prepared it.
CREATE FUNCTION public.save_draft_results_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_updates jsonb
) RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $bind$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Draft save identity changed' USING ERRCODE='42501';
 END IF;
 RETURN public.save_draft_results(_project_id,_updates);
END;
$bind$;
REVOKE ALL ON FUNCTION public.save_draft_results_for_actor(uuid,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.save_draft_results_for_actor(uuid,uuid,uuid,jsonb) TO authenticated;
