-- LL-07 #33 / LL-06 #37 / LL-02 #9: a browser action must not be
-- replayed under a different authenticated laboratory identity after a
-- session change. Existing authoritative calculation and correction
-- procedures still enforce authorization, versioning and workflow.
CREATE FUNCTION public.persist_calculation_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_result_id uuid,_expected_updated_at timestamptz
) RETURNS numeric LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $bind$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Calculation identity changed' USING ERRCODE='42501';
 END IF;
 RETURN public.persist_hardness_result(_project_id,_result_id,_expected_updated_at);
END;
$bind$;
REVOKE ALL ON FUNCTION public.persist_calculation_for_actor(uuid,uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.persist_calculation_for_actor(uuid,uuid,uuid,uuid,timestamptz) TO authenticated;

CREATE FUNCTION public.reopen_approval_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_result_id uuid,
 _expected_updated_at timestamptz,_expected_approved_at timestamptz,_reason text
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $bind$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Correction identity changed' USING ERRCODE='42501';
 END IF;
 PERFORM public.reopen_approved_result(_project_id,_result_id,_expected_updated_at,_expected_approved_at,_reason);
END;
$bind$;
REVOKE ALL ON FUNCTION public.reopen_approval_for_actor(uuid,uuid,uuid,uuid,timestamptz,timestamptz,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.reopen_approval_for_actor(uuid,uuid,uuid,uuid,timestamptz,timestamptz,text) TO authenticated;
