-- #17 CFG-23: reject NEW duplicate laboratory parameter/matrix identities on
-- every authenticated application write, including the old direct insert/update
-- paths. Existing duplicates are evidence; do not delete, merge, or select an
-- arbitrary active method. Offline restore of historical records is not an
-- application write. A full UNIQUE constraint follows reviewed remediation.
CREATE FUNCTION public.guard_new_parameter_matrix_identity()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NEW.organization_id IS NULL OR (auth.uid() IS NULL AND auth.role() IS NULL) THEN
   RETURN NEW;
 END IF;
 IF TG_OP='UPDATE' AND ROW(NEW.organization_id,NEW.parameter_id,NEW.matrix)
   IS NOT DISTINCT FROM ROW(OLD.organization_id,OLD.parameter_id,OLD.matrix) THEN
   RETURN NEW;
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Catalogue identity changes require read committed isolation' USING ERRCODE='25001';
 END IF;
 -- The other catalogue writers already use this exact per-laboratory lock.
 -- Take it before the existence query so a waiting statement sees the
 -- preceding committed insert. The row guard never reads another lab's data.
 PERFORM pg_advisory_xact_lock(hashtextextended(NEW.organization_id::text,97));
 IF EXISTS(SELECT 1 FROM public.parameter_configs c
   WHERE c.organization_id=NEW.organization_id AND c.parameter_id=NEW.parameter_id
     AND c.matrix=NEW.matrix AND c.id IS DISTINCT FROM NEW.id) THEN
   RAISE EXCEPTION 'A configuration already exists for this parameter and matrix; review the existing methods' USING ERRCODE='23505';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_new_parameter_matrix_identity() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_new_parameter_matrix_identity
 BEFORE INSERT OR UPDATE OF organization_id,parameter_id,matrix ON public.parameter_configs
 FOR EACH ROW EXECUTE FUNCTION public.guard_new_parameter_matrix_identity();
