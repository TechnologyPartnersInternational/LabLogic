-- #57: add the preview rule for labs that have already initialized calculation settings.
-- Empty labs retain normal initialization from the registry. No SOP approval is inferred.
INSERT INTO public.calculation_rule_configs(organization_id,rule_id,rule_name,category,enabled,overrides)
SELECT DISTINCT c.organization_id,'CALC_OH','Hydroxide Alkalinity','alkalinity',true,'{}'::jsonb
FROM public.calculation_rule_configs c
WHERE c.organization_id IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM public.calculation_rule_configs x WHERE x.organization_id=c.organization_id AND x.rule_id='CALC_OH'
);
