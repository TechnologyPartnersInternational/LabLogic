-- #33/#57/#9: bind scientific rule changes to the confirmed actor and exact
-- reviewed rule revision. SECURITY INVOKER preserves existing administrator RLS.
CREATE FUNCTION public.update_calculation_rule_for_actor(
 _expected_actor uuid,_expected_lab uuid,_id uuid,_expected_updated_at timestamptz,
 _expected_enabled boolean,_expected_overrides jsonb,_enabled boolean,_overrides jsonb
) RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $rule$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); changed integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
 OR lab IS DISTINCT FROM _expected_lab OR NOT public.is_admin(actor) THEN
  RAISE EXCEPTION 'Laboratory administrator identity changed' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL OR _expected_enabled IS NULL OR _enabled IS NULL
 OR jsonb_typeof(_expected_overrides) IS DISTINCT FROM 'object'
 OR jsonb_typeof(_overrides) IS DISTINCT FROM 'object'
 OR EXISTS (SELECT 1 FROM jsonb_each(_overrides) AS v WHERE jsonb_typeof(v.value) <> 'number') THEN
  RAISE EXCEPTION 'Invalid calculation settings' USING ERRCODE='22023';
 END IF;
 UPDATE public.calculation_rule_configs SET enabled=_enabled,overrides=_overrides
 WHERE id=_id AND organization_id=lab AND updated_at=_expected_updated_at
 AND enabled=_expected_enabled AND overrides=_expected_overrides;
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed<>1 THEN RAISE EXCEPTION 'Calculation rule changed or unavailable' USING ERRCODE='40001'; END IF;
 RETURN true;
END;
$rule$;
REVOKE ALL ON FUNCTION public.update_calculation_rule_for_actor(uuid,uuid,uuid,timestamptz,boolean,jsonb,boolean,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.update_calculation_rule_for_actor(uuid,uuid,uuid,timestamptz,boolean,jsonb,boolean,jsonb) TO authenticated;
