-- #21 PRJ-04: laboratory-specific automatic project references.
-- Existing manually entered references are not rewritten. Allocation is transactional,
-- serialized per laboratory, and retains a yearly high-water mark even after deletion.
ALTER TABLE public.lab_settings ADD CONSTRAINT project_number_format_representation
 CHECK (setting_key <> 'project_number_format' OR
   (setting_value IS NOT NULL AND char_length(setting_value)<=50 AND
    setting_value ~ '^[A-Za-z0-9_./-]*\{YYYY\}[A-Za-z0-9_./-]*\{SEQ:[3-8]\}[A-Za-z0-9_./-]*$'));

CREATE TABLE public.project_number_counters (
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
 number_year integer NOT NULL CHECK (number_year BETWEEN 1 AND 9999),
 last_number bigint NOT NULL CHECK (last_number BETWEEN 1 AND 99999999),
 PRIMARY KEY (organization_id, number_year)
);
ALTER TABLE public.project_number_counters ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.project_number_counters FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.save_lab_setting_for_actor(
  _expected_actor uuid, _expected_lab uuid, _key text, _value text
) RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $$
DECLARE saved text;
BEGIN
 IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM _expected_actor
    OR _expected_lab IS NULL OR public.get_my_org_id() IS DISTINCT FROM _expected_lab
    OR NOT coalesce(public.is_admin(auth.uid()),false) THEN
   RAISE EXCEPTION 'Current laboratory administrator required' USING ERRCODE='42501';
 END IF;
 IF _key IS NULL OR _key NOT IN ('lab_name','lab_short_name','lab_address','lab_phone','lab_email',
     'lab_accreditation','lab_tagline','lab_type','lab_manager_name','lab_qa_contact_name','lab_certificate_logo_rgb','project_number_format')
    OR _value IS NULL
    OR (_key<>'lab_certificate_logo_rgb' AND length(_value)>2000)
    OR (_key='lab_certificate_logo_rgb' AND _value<>'' AND
       (octet_length(_value)<>115200 OR _value ~ '[^A-Za-z0-9+/]')) OR (_key='lab_name' AND btrim(_value)='') THEN
   RAISE EXCEPTION 'Invalid laboratory setting' USING ERRCODE='23514';
 END IF;
 saved:=btrim(_value);
 IF _key='project_number_format' THEN
   PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(_expected_lab::text,1121));
 END IF;
 IF _key='lab_name' THEN
   UPDATE public.organizations SET name=saved WHERE id=_expected_lab;
   IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory unavailable' USING ERRCODE='42501'; END IF;
 ELSIF _key='lab_accreditation' THEN
   UPDATE public.organizations SET accreditation=saved WHERE id=_expected_lab;
   IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 INSERT INTO public.lab_settings(organization_id,setting_key,setting_value)
 VALUES(_expected_lab,_key,saved)
 ON CONFLICT (organization_id,setting_key) DO UPDATE SET setting_value=EXCLUDED.setting_value;
 RETURN saved;
END;
$$;
REVOKE ALL ON FUNCTION public.save_lab_setting_for_actor(uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.save_lab_setting_for_actor(uuid,uuid,text,text) TO authenticated;


CREATE FUNCTION public.assign_project_number() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 lab uuid;
 year_number integer;
 format_text text;
 seq bigint;
 width_number integer;
 candidate text;
 attempt integer;
BEGIN
 IF TG_OP='UPDATE' AND NEW.code IS NOT DISTINCT FROM OLD.code THEN RETURN NEW; END IF;
 -- Trusted database restore/fixtures may replay existing explicit references.
 -- Authenticated callers must use their own active laboratory context.
 IF auth.uid() IS NULL THEN
   IF NEW.code IS NULL OR btrim(NEW.code)='' THEN
     RAISE EXCEPTION 'Automatic numbering requires a laboratory session' USING ERRCODE='42501';
   END IF;
   RETURN NEW;
 END IF;
 lab:=public.get_my_org_id();
 IF lab IS NULL OR NEW.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Current laboratory required' USING ERRCODE='42501';
 END IF;
 -- The existing project RLS and context guard continue to authorize the write.
 -- Serialize manual and automatic references under the same tenant lock.
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(lab::text,1121));
 IF NEW.code IS NOT NULL AND btrim(NEW.code)<>'' THEN RETURN NEW; END IF;
 IF TG_OP<>'INSERT' THEN
   RAISE EXCEPTION 'An existing project reference cannot be cleared' USING ERRCODE='23514';
 END IF;
 IF current_setting('transaction_isolation') <> 'read committed' THEN
   RAISE EXCEPTION 'Automatic numbering requires read committed isolation' USING ERRCODE='25000';
 END IF;
 year_number:=extract(year FROM (statement_timestamp() AT TIME ZONE 'UTC'))::integer;
 SELECT setting_value INTO format_text FROM public.lab_settings
 WHERE organization_id=lab AND setting_key='project_number_format';
 format_text:=coalesce(format_text,'PRJ-{YYYY}-{SEQ:4}');
 width_number:=substring(format_text FROM '\{SEQ:([3-8])\}')::integer;
 FOR attempt IN 1..10000 LOOP
   INSERT INTO public.project_number_counters AS c(organization_id,number_year,last_number)
     VALUES(lab,year_number,1)
   ON CONFLICT (organization_id,number_year) DO UPDATE SET last_number=c.last_number+1
     RETURNING last_number INTO seq;
   candidate:=replace(replace(format_text,'{YYYY}',year_number::text),
     '{SEQ:'||width_number::text||'}',
     lpad(seq::text,greatest(width_number,char_length(seq::text)),'0'));
   IF NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.organization_id=lab AND p.code=candidate) THEN
     NEW.code:=candidate;
     RETURN NEW;
   END IF;
 END LOOP;
 RAISE EXCEPTION 'Automatic project reference range exhausted; contact laboratory administrator' USING ERRCODE='23514';
END;
$$;
REVOKE ALL ON FUNCTION public.assign_project_number() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zzz_assign_project_number
 BEFORE INSERT OR UPDATE OF code ON public.projects
 FOR EACH ROW EXECUTE FUNCTION public.assign_project_number();
