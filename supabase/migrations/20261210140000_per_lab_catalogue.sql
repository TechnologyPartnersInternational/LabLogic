ALTER TABLE public.projects DROP CONSTRAINT IF EXISTS projects_code_key;
ALTER TABLE public.methods DROP CONSTRAINT IF EXISTS methods_code_key;
ALTER TABLE public.lab_settings DROP CONSTRAINT IF EXISTS lab_settings_setting_key_key;
ALTER TABLE public.validation_rule_configs DROP CONSTRAINT IF EXISTS validation_rule_configs_rule_id_key;

DO $$
DECLARE
  c record;
BEGIN
  FOR c IN SELECT * FROM (VALUES
    ('projects', 'projects_organization_id_code_key', 'code'),
    ('methods', 'methods_organization_id_code_key', 'code'),
    ('lab_settings', 'lab_settings_organization_id_setting_key_key', 'setting_key'),
    ('validation_rule_configs', 'validation_rule_configs_organization_id_rule_id_key', 'rule_id')
  ) AS v(tbl, name, col)
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_constraint
      WHERE conname = c.name AND conrelid = format('public.%I', c.tbl)::regclass
    ) THEN
      EXECUTE format(
        'ALTER TABLE public.%I ADD CONSTRAINT %I UNIQUE NULLS NOT DISTINCT (organization_id, %I)',
        c.tbl, c.name, c.col
      );
    END IF;
  END LOOP;
END $$;

DO $$
DECLARE
  c record;
BEGIN
  FOR c IN
    SELECT conname FROM pg_constraint
    WHERE conrelid = 'public.methods'::regclass AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%''APHA''%'
  LOOP
    EXECUTE format('ALTER TABLE public.methods DROP CONSTRAINT %I', c.conname);
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'methods_organization_not_empty' AND conrelid = 'public.methods'::regclass
  ) THEN
    ALTER TABLE public.methods
      ADD CONSTRAINT methods_organization_not_empty CHECK (btrim(organization) <> '');
  END IF;
END $$;

-- Rows with no laboratory are the starter set every new laboratory is given a copy of.
CREATE OR REPLACE FUNCTION public.copy_starter_set(_org_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF _org_id IS NULL THEN
    RAISE EXCEPTION 'A laboratory is required';
  END IF;

  INSERT INTO public.methods (code, name, organization, description, organization_id)
  SELECT code, name, organization, description, _org_id
  FROM public.methods
  WHERE organization_id IS NULL
  ON CONFLICT (organization_id, code) DO NOTHING;

  INSERT INTO public.parameters (name, abbreviation, lab_section, cas_number, analyte_group, result_type, department_id, organization_id)
  SELECT DISTINCT ON (t.name, t.lab_section)
    t.name, t.abbreviation, t.lab_section, t.cas_number, t.analyte_group, t.result_type, d.id, _org_id
  FROM public.parameters t
  LEFT JOIN public.departments td ON td.id = t.department_id
  LEFT JOIN public.departments d ON d.organization_id = _org_id AND d.slug = td.slug
  WHERE t.organization_id IS NULL
    AND NOT EXISTS (
      SELECT 1 FROM public.parameters p
      WHERE p.organization_id = _org_id AND p.name = t.name AND p.lab_section = t.lab_section
    )
  ORDER BY t.name, t.lab_section, t.created_at, t.id;

  INSERT INTO public.parameter_configs (
    parameter_id, matrix, method_id, canonical_unit, allowed_units, mdl, loq,
    min_value, max_value, decimal_places, report_below_mdl_as, organization_id
  )
  SELECT DISTINCT ON (lp.id, c.matrix, lm.id)
    lp.id, c.matrix, lm.id, c.canonical_unit, c.allowed_units, c.mdl, c.loq,
    c.min_value, c.max_value, c.decimal_places, c.report_below_mdl_as, _org_id
  FROM public.parameter_configs c
  JOIN public.parameters tp ON tp.id = c.parameter_id AND tp.organization_id IS NULL
  JOIN public.methods tm ON tm.id = c.method_id AND tm.organization_id IS NULL
  JOIN public.methods lm ON lm.organization_id = _org_id AND lm.code = tm.code
  CROSS JOIN LATERAL (
    SELECT p.id FROM public.parameters p
    WHERE p.organization_id = _org_id AND p.name = tp.name AND p.lab_section = tp.lab_section
    ORDER BY p.created_at, p.id
    LIMIT 1
  ) lp
  WHERE c.organization_id IS NULL
    AND NOT EXISTS (
      SELECT 1 FROM public.parameter_configs e
      WHERE e.parameter_id = lp.id AND e.matrix = c.matrix AND e.method_id = lm.id
    )
  ORDER BY lp.id, c.matrix, lm.id, c.created_at, c.id;

  INSERT INTO public.validation_rule_configs (rule_id, rule_name, category, description, enabled, thresholds, organization_id)
  SELECT rule_id, rule_name, category, description, enabled, thresholds, _org_id
  FROM public.validation_rule_configs
  WHERE organization_id IS NULL
  ON CONFLICT (organization_id, rule_id) DO NOTHING;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.copy_starter_set(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.copy_starter_set(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.register_organization(
  _user_id uuid, _org_name text, _org_slug text,
  _logo_url text DEFAULT NULL, _industry_suite text DEFAULT NULL, _accreditation text DEFAULT NULL
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE _org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR _user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You can only register a laboratory for your own account' USING ERRCODE = '42501';
  END IF;

  -- Lock the profile so two parallel calls cannot both pass the check below.
  PERFORM 1 FROM public.profiles WHERE id = _user_id FOR UPDATE;

  IF EXISTS (SELECT 1 FROM public.profiles WHERE id = _user_id AND organization_id IS NOT NULL)
     OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND organization_id IS NOT NULL) THEN
    RAISE EXCEPTION 'This account already belongs to a laboratory' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.organizations (name, slug, logo_url, industry_suite, accreditation, created_by)
  VALUES (_org_name, _org_slug, _logo_url, _industry_suite, _accreditation, _user_id)
  RETURNING id INTO _org_id;

  UPDATE public.profiles SET organization_id = _org_id WHERE id = _user_id;
  INSERT INTO public.user_roles (user_id, role, organization_id) VALUES (_user_id, 'admin', _org_id);
  PERFORM public.copy_starter_set(_org_id);
  RETURN _org_id;
END;
$$;

INSERT INTO public.methods (code, name, organization, description, organization_id)
SELECT m.code, m.name, m.organization, m.description, o.id
FROM public.methods m
CROSS JOIN public.organizations o
WHERE m.organization_id IS NULL
ON CONFLICT (organization_id, code) DO NOTHING;

INSERT INTO public.validation_rule_configs (rule_id, rule_name, category, description, enabled, thresholds, organization_id)
SELECT v.rule_id, v.rule_name, v.category, v.description, v.enabled, v.thresholds, o.id
FROM public.validation_rule_configs v
CROSS JOIN public.organizations o
WHERE v.organization_id IS NULL
ON CONFLICT (organization_id, rule_id) DO NOTHING;

DO $$
DECLARE
  cfg record;
  own_method uuid;
  kept integer := 0;
BEGIN
  FOR cfg IN
    SELECT c.id, c.organization_id, c.parameter_id, c.matrix, m.id AS method_id, m.code
    FROM public.parameter_configs c
    JOIN public.methods m ON m.id = c.method_id
    WHERE c.organization_id IS NOT NULL
      AND m.organization_id IS DISTINCT FROM c.organization_id
    ORDER BY c.created_at, c.id
  LOOP
    INSERT INTO public.methods (code, name, organization, description, organization_id)
    SELECT code, name, organization, description, cfg.organization_id
    FROM public.methods WHERE id = cfg.method_id
    ON CONFLICT (organization_id, code) DO NOTHING;

    SELECT id INTO own_method FROM public.methods
    WHERE organization_id = cfg.organization_id AND code = cfg.code;

    IF EXISTS (
      SELECT 1 FROM public.parameter_configs
      WHERE parameter_id = cfg.parameter_id AND matrix = cfg.matrix AND method_id = own_method
    ) THEN
      kept := kept + 1;
    ELSE
      UPDATE public.parameter_configs SET method_id = own_method WHERE id = cfg.id;
    END IF;
  END LOOP;

  IF kept > 0 THEN
    RAISE WARNING '% parameter configs still use another laboratory''s method: their laboratory already has the same configuration on its own method', kept;
  END IF;
END $$;

DROP POLICY IF EXISTS "Members read lab and shared methods" ON public.methods;
DROP POLICY IF EXISTS "Members read lab methods" ON public.methods;
CREATE POLICY "Members read lab methods" ON public.methods
  FOR SELECT TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()));
