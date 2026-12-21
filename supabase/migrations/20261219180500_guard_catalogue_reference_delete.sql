-- #17 CFG-15. Protect configured analytical catalogue identities at the
-- database boundary, including direct authenticated API calls. Departments
-- are deactivated rather than deleted so existing assignments remain intact.
CREATE FUNCTION public.guard_catalogue_reference_delete()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL AND auth.role() IS NULL THEN RETURN OLD; END IF;
 IF TG_TABLE_NAME='departments' THEN
   RAISE EXCEPTION 'Departments cannot be deleted; deactivate the department instead' USING ERRCODE='23503';
 ELSIF TG_TABLE_NAME='parameters' THEN
   IF EXISTS (SELECT 1 FROM public.parameter_configs c WHERE c.parameter_id=OLD.id) THEN
     RAISE EXCEPTION 'This parameter has matrix configurations and cannot be deleted' USING ERRCODE='23503';
   END IF;
 ELSIF TG_TABLE_NAME='methods' THEN
   IF EXISTS (SELECT 1 FROM public.parameter_configs c WHERE c.method_id=OLD.id) THEN
     RAISE EXCEPTION 'This method is used by matrix configurations and cannot be deleted' USING ERRCODE='23503';
   END IF;
 END IF;
 RETURN OLD;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_catalogue_reference_delete() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_catalogue_reference_delete BEFORE DELETE ON public.parameters
 FOR EACH ROW EXECUTE FUNCTION public.guard_catalogue_reference_delete();
CREATE TRIGGER guard_catalogue_reference_delete BEFORE DELETE ON public.methods
 FOR EACH ROW EXECUTE FUNCTION public.guard_catalogue_reference_delete();
CREATE TRIGGER guard_catalogue_reference_delete BEFORE DELETE ON public.departments
 FOR EACH ROW EXECUTE FUNCTION public.guard_catalogue_reference_delete();
