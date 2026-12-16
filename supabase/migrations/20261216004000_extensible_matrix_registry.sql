-- Preserve every issued matrix code while removing the enum restriction from analytical records.
ALTER TABLE public.parameter_configs DROP CONSTRAINT parameter_config_limits_valid;
ALTER TABLE public.starter_matrix_profiles DROP CONSTRAINT starter_matrix_profiles_matrix_check;
DROP TRIGGER zz_guard_assigned_sample_matrix ON public.samples;
ALTER TABLE public.samples ALTER COLUMN matrix TYPE text USING matrix::text;
ALTER TABLE public.parameter_configs ALTER COLUMN matrix TYPE text USING matrix::text;
ALTER TABLE public.test_packages ALTER COLUMN matrices TYPE text[] USING matrices::text[];
ALTER TABLE public.starter_matrix_profiles ALTER COLUMN matrix TYPE text USING matrix::text;
ALTER TABLE public.starter_matrix_profiles ADD CHECK (matrix <> 'water');
ALTER TABLE public.parameter_configs ADD CONSTRAINT parameter_config_limits_valid CHECK (
  (mdl >= 0 OR (mdl = -500 AND loq = -500 AND canonical_unit = 'mV' AND matrix IN ('surface_water','wastewater')))
  AND loq >= mdl AND mdl <> 'NaN'::numeric AND loq <> 'NaN'::numeric
  AND (min_value IS NULL OR min_value <> 'NaN'::numeric)
  AND (max_value IS NULL OR max_value <> 'NaN'::numeric)
  AND (min_value IS NULL OR max_value IS NULL OR max_value >= min_value)
  AND decimal_places BETWEEN 0 AND 10 AND btrim(canonical_unit) <> ''
) NOT VALID;
CREATE TRIGGER zz_guard_assigned_sample_matrix BEFORE UPDATE OF matrix ON public.samples
  FOR EACH ROW EXECUTE FUNCTION public.guard_assigned_sample_matrix();

CREATE OR REPLACE FUNCTION public.guard_result_matrix_context()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE lab uuid:=public.get_my_org_id(); sample_matrix text; config_matrix text;
BEGIN
 IF auth.uid() IS NULL THEN
   -- Offline fixture/migration writes remain available; ordinary result guard
   -- independently refuses unauthenticated service API writes.
   RETURN NEW;
 END IF;
 IF lab IS NULL OR NEW.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Laboratory result context required' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Result context requires read committed isolation' USING ERRCODE='25001';
 END IF;
 SELECT s.matrix INTO sample_matrix FROM public.samples s WHERE s.id=NEW.sample_id AND s.organization_id=lab;
 -- The configuration integrity trigger takes FOR UPDATE before changing
 -- referenced fields, which conflicts with this key-share lock.
 SELECT c.matrix INTO config_matrix FROM public.parameter_configs c
 WHERE c.id=NEW.parameter_config_id AND c.organization_id=lab FOR KEY SHARE;
 IF sample_matrix IS NULL OR config_matrix IS DISTINCT FROM sample_matrix THEN
   RAISE EXCEPTION 'Assigned test matrix must match the physical sample matrix' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_result_matrix_context() FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE public.starter_packs (
  id text PRIMARY KEY CHECK (id ~ '^[a-z][a-z0-9_]{1,63}$'),
  name text NOT NULL,
  description text NOT NULL
);
CREATE TABLE public.starter_pack_matrices (
  pack_id text NOT NULL REFERENCES public.starter_packs(id),
  code text NOT NULL CHECK (code ~ '^[a-z][a-z0-9_]{1,63}$' AND code <> 'water'),
  label text NOT NULL CHECK (length(btrim(label)) BETWEEN 2 AND 100),
  PRIMARY KEY (pack_id,code)
);
CREATE TABLE public.industry_starter_profiles (
  pack_id text NOT NULL,
  matrix text NOT NULL,
  parameter_name text NOT NULL,
  abbreviation text NOT NULL,
  lab_section public.lab_section NOT NULL,
  analyte_group text NOT NULL,
  result_type public.result_type NOT NULL,
  method_code text NOT NULL,
  method_name text NOT NULL,
  method_organization text NOT NULL,
  method_description text NOT NULL,
  reporting_unit text NOT NULL,
  reporting_basis text NOT NULL,
  PRIMARY KEY (pack_id,matrix,parameter_name,lab_section),
  FOREIGN KEY (pack_id,matrix) REFERENCES public.starter_pack_matrices(pack_id,code)
);
CREATE TABLE public.lab_matrices (
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  code text NOT NULL CHECK (code ~ '^[a-z][a-z0-9_]{1,63}$' AND code NOT IN ('all','custom')),
  label text NOT NULL CHECK (length(btrim(label)) BETWEEN 2 AND 100),
  PRIMARY KEY (organization_id,code)
);
CREATE TABLE public.lab_starter_packs (
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  pack_id text NOT NULL REFERENCES public.starter_packs(id),
  installed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (organization_id,pack_id)
);
ALTER TABLE public.starter_packs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.starter_pack_matrices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.industry_starter_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lab_matrices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lab_starter_packs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.starter_packs,public.starter_pack_matrices,public.industry_starter_profiles,public.lab_matrices,public.lab_starter_packs FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.starter_packs,public.starter_pack_matrices,public.industry_starter_profiles,public.lab_matrices,public.lab_starter_packs TO authenticated;
CREATE POLICY "Read starter pack metadata" ON public.starter_packs FOR SELECT TO authenticated USING (true);
CREATE POLICY "Read starter matrix definitions" ON public.starter_pack_matrices FOR SELECT TO authenticated USING (true);
CREATE POLICY "Read industry reference profiles" ON public.industry_starter_profiles FOR SELECT TO authenticated USING (true);
CREATE POLICY "Read own laboratory matrix registry" ON public.lab_matrices FOR SELECT TO authenticated USING (organization_id=public.get_my_org_id());
CREATE POLICY "Read own installed starter packs" ON public.lab_starter_packs FOR SELECT TO authenticated USING (organization_id=public.get_my_org_id());

INSERT INTO public.starter_packs VALUES ('environmental','Environmental','Water, air, soil, sediment, sludge, vegetation and fish.');
INSERT INTO public.starter_pack_matrices VALUES
 ('environmental','surface_water','Surface Water'),('environmental','seawater','Seawater'),
 ('environmental','groundwater','Groundwater'),('environmental','stormwater','Stormwater'),
 ('environmental','borehole_water','Borehole Water'),('environmental','wastewater','Wastewater'),
 ('environmental','sediment','Sediment'),('environmental','soil','Soil'),('environmental','sludge','Sludge'),
 ('environmental','air','Air'),('environmental','vegetation','Vegetation'),('environmental','fish','Fish');

-- Historical and existing laboratories retain every previously supported matrix.
INSERT INTO public.lab_matrices(organization_id,code,label)
SELECT o.id,m.code,m.label FROM public.organizations o CROSS JOIN public.starter_pack_matrices m WHERE m.pack_id='environmental';
INSERT INTO public.lab_matrices(organization_id,code,label)
SELECT id,'water','Water (legacy)' FROM public.organizations;

CREATE FUNCTION public.seed_new_lab_matrix_registry() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE selected_pack text:=coalesce(NEW.industry_suite,'environmental');
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.starter_packs WHERE id=selected_pack) THEN selected_pack:='environmental'; END IF;
 INSERT INTO public.lab_matrices(organization_id,code,label)
 SELECT NEW.id,code,label FROM public.starter_pack_matrices WHERE pack_id=selected_pack ON CONFLICT DO NOTHING;
 IF selected_pack='environmental' THEN
  INSERT INTO public.lab_matrices VALUES(NEW.id,'water','Water (legacy)') ON CONFLICT DO NOTHING;
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.seed_new_lab_matrix_registry() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER seed_lab_matrix_registry AFTER INSERT ON public.organizations
FOR EACH ROW EXECUTE FUNCTION public.seed_new_lab_matrix_registry();

CREATE FUNCTION public.guard_registered_matrix() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE codes text[];
BEGIN
 IF TG_TABLE_NAME='test_packages' THEN codes:=NEW.matrices;
 ELSE codes:=ARRAY[NEW.matrix]; END IF;
 IF NEW.organization_id IS NULL THEN
   IF EXISTS(SELECT 1 FROM unnest(codes) AS c(code) WHERE c.code IS NULL OR
       (c.code<>'water' AND NOT EXISTS(SELECT 1 FROM public.starter_pack_matrices m WHERE m.code=c.code))) THEN
     RAISE EXCEPTION 'Unknown starter matrix' USING ERRCODE='23514';
   END IF;
 ELSIF EXISTS(SELECT 1 FROM unnest(codes) AS c(code) WHERE c.code IS NULL OR
     NOT EXISTS(SELECT 1 FROM public.lab_matrices m WHERE m.organization_id=NEW.organization_id AND m.code=c.code)) THEN
   RAISE EXCEPTION 'Select a matrix registered in this laboratory' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_registered_matrix() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_registered_sample_matrix BEFORE INSERT OR UPDATE OF matrix,organization_id ON public.samples
  FOR EACH ROW EXECUTE FUNCTION public.guard_registered_matrix();
CREATE TRIGGER guard_registered_test_matrix BEFORE INSERT OR UPDATE OF matrix,organization_id ON public.parameter_configs
  FOR EACH ROW EXECUTE FUNCTION public.guard_registered_matrix();
CREATE TRIGGER guard_registered_package_matrices BEFORE INSERT OR UPDATE OF matrices,organization_id ON public.test_packages
  FOR EACH ROW EXECUTE FUNCTION public.guard_registered_matrix();

CREATE FUNCTION public.create_lab_matrix(_expected_actor uuid,_expected_lab uuid,_code text,_label text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
  OR NOT coalesce(public.is_admin(actor),false) THEN RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE='42501'; END IF;
 IF _code IS NULL OR _code !~ '^[a-z][a-z0-9_]{1,63}$' OR _code IN ('all','custom','water') OR
  length(btrim(coalesce(_label,''))) NOT BETWEEN 2 AND 100 THEN
  RAISE EXCEPTION 'Provide a valid matrix code and label' USING ERRCODE='23514';
 END IF;
 IF EXISTS(SELECT 1 FROM public.starter_pack_matrices WHERE code=_code) THEN
  RAISE EXCEPTION 'This matrix is part of a starter pack; install that pack instead' USING ERRCODE='23514';
 END IF;
 INSERT INTO public.lab_matrices(organization_id,code,label) VALUES(lab,_code,btrim(_label));
 RETURN _code;
END;
$$;
REVOKE ALL ON FUNCTION public.create_lab_matrix(uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.create_lab_matrix(uuid,uuid,text,text) TO authenticated;
