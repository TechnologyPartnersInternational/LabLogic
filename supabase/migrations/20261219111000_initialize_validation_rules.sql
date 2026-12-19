-- #34: explicit, idempotent initialization of the existing engine's
-- advisory defaults. No approval policy or automatic acceptance is inferred.
CREATE FUNCTION public.initialize_validation_rules_for_actor(_expected_actor uuid,_expected_lab uuid)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); inserted integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
 OR lab IS DISTINCT FROM _expected_lab OR NOT public.is_admin(actor) THEN
  RAISE EXCEPTION 'Laboratory administrator identity changed' USING ERRCODE='42501';
 END IF;
 INSERT INTO public.validation_rule_configs(organization_id,rule_id,rule_name,category,description,enabled,thresholds)
 SELECT lab,v.rule_id,v.rule_name,v.category,v.description,true,v.thresholds::jsonb
 FROM (VALUES
  ('hydrocarbon_hierarchy','Hydrocarbon hierarchy','hydrocarbons','Comparable measured hydrocarbon concentrations.','{}'),
  ('cod_bod_ratio','COD and BOD consistency','oxygen_demand','Comparable oxygen-demand measurements; typical ratio advisory for wastewater only.','{"typical_ratio_min":1.5,"typical_ratio_max":4}'),
  ('tds_conductivity','TDS and conductivity consistency','conductivity','Water-type factor and tolerance are controlled by the calculation profile.','{}'),
  ('nitrogen_species','Nitrogen species','nitrogen','Comparable nitrogen species on nitrogen basis.','{}'),
  ('solids_balance','Solids balance','solids','Comparable total, suspended and dissolved solids.','{"tolerance_percent":15}'),
  ('alkalinity_ph','Alkalinity and pH','alkalinity','Freshwater contextual advisory.','{"low_ph_threshold":4.5,"high_alkalinity_threshold":50}'),
  ('hardness_balance','Hardness balance','hardness','Comparable hardness on calcium carbonate basis.','{"tolerance_percent":10}'),
  ('ionic_balance','Ionic balance','ionic','Applicable water ion balance with required measured ions.','{"warning_threshold_percent":10,"error_threshold_percent":15}')
 ) AS v(rule_id,rule_name,category,description,thresholds)
 ON CONFLICT (organization_id,rule_id) DO NOTHING;
 GET DIAGNOSTICS inserted=ROW_COUNT;
 RETURN inserted;
END;
$$;
REVOKE ALL ON FUNCTION public.initialize_validation_rules_for_actor(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.initialize_validation_rules_for_actor(uuid,uuid) TO authenticated;
