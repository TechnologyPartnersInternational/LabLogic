-- #36: sample completion follows the analytical transaction, never a browser
-- polling loop. Project release remains a distinct authorized operation.
-- The existing parent-project lock serializes child writes and release.
-- Historical records are not silently backfilled; offline fixtures are not
-- modified. Reconciliation of untouched legacy records needs separate review.
CREATE FUNCTION public.derive_sample_status_from_results()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 sample_key uuid; lab uuid; sample_row public.samples%ROWTYPE;
 total bigint; approved bigint; started bigint; next_status public.sample_status;
BEGIN
 IF TG_OP='DELETE' THEN sample_key:=OLD.sample_id; lab:=OLD.organization_id;
 ELSE sample_key:=NEW.sample_id; lab:=NEW.organization_id; END IF;
 IF auth.uid() IS NULL THEN RETURN NULL; END IF;
 IF lab IS NULL OR lab IS DISTINCT FROM public.get_my_org_id() THEN
   RAISE EXCEPTION 'Laboratory sample access required' USING ERRCODE='42501';
 END IF;
 -- Every ordinary result write has already acquired the parent lock.
 SELECT * INTO sample_row FROM public.samples WHERE id=sample_key AND organization_id=lab;
 IF NOT FOUND OR sample_row.status='released' THEN RETURN NULL; END IF;
 SELECT count(*),
   count(*) FILTER (WHERE r.organization_id=lab AND r.status='approved'
     AND nullif(btrim(r.entered_value),'') IS NOT NULL
     AND r.entered_by IS NOT NULL AND r.reviewed_by IS NOT NULL AND r.reviewed_at IS NOT NULL
     AND r.approved_by IS NOT NULL AND r.approved_at IS NOT NULL
     AND r.entered_by<>r.reviewed_by AND r.entered_by<>r.approved_by AND r.reviewed_by<>r.approved_by),
   count(*) FILTER (WHERE r.status<>'draft' OR nullif(btrim(r.entered_value),'') IS NOT NULL OR r.canonical_value IS NOT NULL)
 INTO total,approved,started FROM public.results r WHERE r.sample_id=sample_key;
 IF total>0 AND approved=total THEN
   next_status:='completed';
 ELSIF started>0 OR sample_row.status IN ('in_progress','completed') THEN
   next_status:='in_progress';
 ELSE
   next_status:='received';
 END IF;
 UPDATE public.samples SET status=next_status
 WHERE id=sample_key AND organization_id=lab AND status<>next_status AND status<>'released';
 RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.derive_sample_status_from_results() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER derive_sample_status_from_results AFTER INSERT OR UPDATE OR DELETE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.derive_sample_status_from_results();

-- Keep the pre-existing manual received -> in_progress "start analysis"
-- workflow. Only trusted analytical/release transactions can mark completion
-- or override it. Existing release guard remains in effect.
CREATE FUNCTION public.guard_derived_sample_completion()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $$
BEGIN
 IF current_user IN ('postgres','supabase_admin') THEN RETURN NEW; END IF;
 IF TG_OP='INSERT' THEN
   IF NEW.status='completed' THEN RAISE EXCEPTION 'Sample completion is derived from results' USING ERRCODE='42501'; END IF;
 ELSIF NEW.status IS DISTINCT FROM OLD.status AND (NEW.status='completed' OR OLD.status='completed') THEN
   RAISE EXCEPTION 'Sample completion is derived from results' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_derived_sample_completion() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_derived_sample_completion BEFORE INSERT OR UPDATE OF status ON public.samples
 FOR EACH ROW EXECUTE FUNCTION public.guard_derived_sample_completion();
