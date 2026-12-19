-- Standard department slugs are stable starter-catalogue and legacy-section keys.
-- Renaming the displayed name must not change them. Custom department renames
-- retain existing behavior, but cannot be used to acquire a reserved identity.
-- Existing ambiguous/historical renames are not guessed or reassigned.
CREATE FUNCTION public.guard_standard_department_slug()
RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
  IF NEW.slug IS DISTINCT FROM OLD.slug AND
     (OLD.slug IN ('wet-chemistry','instrumentation','microbiology') OR
      NEW.slug IN ('wet-chemistry','instrumentation','microbiology')) THEN
    RAISE EXCEPTION 'Standard department identity cannot be changed; edit its display name instead'
      USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_standard_department_slug() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER guard_standard_department_slug BEFORE UPDATE OF slug ON public.departments
FOR EACH ROW EXECUTE FUNCTION public.guard_standard_department_slug();
