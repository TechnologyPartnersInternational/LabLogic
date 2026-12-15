-- Preserve existing admin-only RLS and bind validation settings to the reviewed revision.
CREATE FUNCTION public.update_validation_rule_for_actor(
 _expected_actor uuid,_expected_lab uuid,_id uuid,_expected_updated_at timestamptz,
 _expected_enabled boolean,_expected_thresholds jsonb,_enabled boolean,_thresholds jsonb
) RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $rule$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); changed integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
 OR lab IS DISTINCT FROM _expected_lab OR NOT public.is_admin(actor) THEN
  RAISE EXCEPTION 'Laboratory administrator identity changed' USING ERRCODE='42501';
 END IF;
 IF _expected_updated_at IS NULL OR _expected_enabled IS NULL OR _enabled IS NULL
 OR jsonb_typeof(_expected_thresholds) IS DISTINCT FROM 'object'
 OR jsonb_typeof(_thresholds) IS DISTINCT FROM 'object' THEN
  RAISE EXCEPTION 'Invalid validation settings' USING ERRCODE='22023';
 END IF;
 IF _thresholds IS DISTINCT FROM _expected_thresholds THEN
  IF EXISTS (SELECT 1 FROM jsonb_each(_thresholds) AS v WHERE jsonb_typeof(v.value) <> 'number')
  OR EXISTS (SELECT 1 FROM jsonb_object_keys(_thresholds) AS k(key) WHERE NOT (_expected_thresholds ? k.key))
  OR EXISTS (SELECT 1 FROM jsonb_object_keys(_expected_thresholds) AS k(key) WHERE NOT (_thresholds ? k.key)) THEN
   RAISE EXCEPTION 'Invalid validation threshold fields' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each_text(_thresholds) AS v WHERE v.value::numeric < 0)
  OR (_thresholds->>'ratio_min')::numeric > (_thresholds->>'ratio_max')::numeric
  OR (_thresholds->>'typical_ratio_min')::numeric > (_thresholds->>'typical_ratio_max')::numeric
  OR (_thresholds->>'warning_threshold_percent')::numeric > (_thresholds->>'error_threshold_percent')::numeric THEN
   RAISE EXCEPTION 'Invalid validation threshold range' USING ERRCODE='22023';
  END IF;
 END IF;
 UPDATE public.validation_rule_configs SET enabled=_enabled,
 thresholds=CASE WHEN _thresholds IS DISTINCT FROM _expected_thresholds THEN _thresholds ELSE thresholds END
 WHERE id=_id AND organization_id=lab AND updated_at=_expected_updated_at
 AND enabled=_expected_enabled AND COALESCE(thresholds,'{}'::jsonb)=_expected_thresholds;
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed<>1 THEN RAISE EXCEPTION 'Validation rule changed or unavailable' USING ERRCODE='40001'; END IF;
 RETURN true;
END;
$rule$;
REVOKE ALL ON FUNCTION public.update_validation_rule_for_actor(uuid,uuid,uuid,timestamptz,boolean,jsonb,boolean,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.update_validation_rule_for_actor(uuid,uuid,uuid,timestamptz,boolean,jsonb,boolean,jsonb) TO authenticated;
