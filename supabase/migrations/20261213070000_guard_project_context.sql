-- #9/#21/#38: enforce tenant-consistent client and project chronology.
-- Preserve untouched historical dates; validate changed dates and release.
CREATE FUNCTION public.guard_project_context()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $guard$
DECLARE
 lab uuid := public.get_my_org_id();
 observed date;
 previous_date date;
 check_dates boolean;
BEGIN
 IF auth.uid() IS NULL THEN RETURN NEW; END IF;
 IF lab IS NULL OR NEW.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.clients c WHERE c.id=NEW.client_id AND c.organization_id=lab) THEN
   RAISE EXCEPTION 'Select a client from your laboratory' USING ERRCODE='42501';
 END IF;
 check_dates := TG_OP='INSERT';
 IF TG_OP='UPDATE' THEN
   check_dates := ROW(NEW.sample_collection_date,NEW.sample_receipt_date,NEW.analysis_start_date,NEW.analysis_end_date,NEW.results_issued_date)
     IS DISTINCT FROM ROW(OLD.sample_collection_date,OLD.sample_receipt_date,OLD.analysis_start_date,OLD.analysis_end_date,OLD.results_issued_date);
 END IF;
 IF check_dates THEN
   FOREACH observed IN ARRAY ARRAY[NEW.sample_collection_date,NEW.sample_receipt_date,NEW.analysis_start_date,NEW.analysis_end_date,NEW.results_issued_date] LOOP
     IF observed IS NULL THEN CONTINUE; END IF;
     IF previous_date IS NOT NULL AND observed < previous_date THEN
       RAISE EXCEPTION 'Collection, receipt, analysis and issue dates must be in chronological order' USING ERRCODE='23514';
     END IF;
     previous_date := observed;
   END LOOP;
 END IF;
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_project_context() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zz_guard_project_context BEFORE INSERT OR UPDATE ON public.projects
 FOR EACH ROW EXECUTE FUNCTION public.guard_project_context();
