-- #8: publish only a bounded, derived Reports invalidation record, never raw
-- results, samples, or projects. One row per extant project; no scientific data,
-- history, counts or timestamps. Signals are disposable cache metadata, not
-- analytical records or archive evidence. PostgreSQL Changes rechecks table RLS.
CREATE TABLE public.report_refresh_signals (
  project_id uuid PRIMARY KEY REFERENCES public.projects(id) ON DELETE CASCADE,
  organization_id uuid NOT NULL,
  revision uuid NOT NULL DEFAULT pg_catalog.gen_random_uuid()
);
ALTER TABLE public.report_refresh_signals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.report_refresh_signals FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.report_refresh_signals TO authenticated;
CREATE POLICY "Active reporting roles read own refresh signals"
 ON public.report_refresh_signals FOR SELECT TO authenticated
 USING (organization_id=(SELECT public.get_my_org_id())
   AND (public.is_admin((SELECT auth.uid()))
     OR public.has_role((SELECT auth.uid()),'lab_supervisor'::public.lab_role)
     OR public.has_role((SELECT auth.uid()),'qa_officer'::public.lab_role)));

-- Each statement produces at most one signal per affected project, even when
-- a review changes thousands of results. Join the authoritative parent scope.
-- Project removal is handled by FK cascade and the existing bounded read poll:
-- never subscribe to unfilterable DELETE events.
CREATE FUNCTION public.emit_report_refresh_signals()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
 IF TG_TABLE_NAME='projects' THEN
   INSERT INTO public.report_refresh_signals(project_id,organization_id)
   SELECT DISTINCT p.id,p.organization_id FROM changed_rows c
     JOIN public.projects p ON p.id=c.id AND p.organization_id=c.organization_id
     ORDER BY p.id
   ON CONFLICT(project_id) DO UPDATE SET organization_id=excluded.organization_id,
       revision=excluded.revision;
 ELSIF TG_TABLE_NAME='samples' THEN
   INSERT INTO public.report_refresh_signals(project_id,organization_id)
   SELECT DISTINCT p.id,p.organization_id FROM changed_rows c
     JOIN public.projects p ON p.id=c.project_id AND p.organization_id=c.organization_id
     ORDER BY p.id
   ON CONFLICT(project_id) DO UPDATE SET organization_id=excluded.organization_id,
       revision=excluded.revision;
 ELSIF TG_TABLE_NAME='results' THEN
   INSERT INTO public.report_refresh_signals(project_id,organization_id)
   SELECT DISTINCT p.id,p.organization_id FROM changed_rows c
     JOIN public.samples s ON s.id=c.sample_id AND s.organization_id=c.organization_id
     JOIN public.projects p ON p.id=s.project_id AND p.organization_id=s.organization_id
     ORDER BY p.id
   ON CONFLICT(project_id) DO UPDATE SET organization_id=excluded.organization_id,
       revision=excluded.revision;
 ELSE
   RAISE EXCEPTION 'Unsupported report refresh source';
 END IF;
 RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public.emit_report_refresh_signals() FROM PUBLIC,anon,authenticated,service_role;

CREATE TRIGGER emit_project_refresh_insert AFTER INSERT ON public.projects
 REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION public.emit_report_refresh_signals();
CREATE TRIGGER emit_project_refresh_update AFTER UPDATE ON public.projects
 REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION public.emit_report_refresh_signals();
CREATE TRIGGER emit_sample_refresh_insert AFTER INSERT ON public.samples
 REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION public.emit_report_refresh_signals();
CREATE TRIGGER emit_sample_refresh_update AFTER UPDATE ON public.samples
 REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION public.emit_report_refresh_signals();
CREATE TRIGGER emit_sample_refresh_delete AFTER DELETE ON public.samples
 REFERENCING OLD TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION public.emit_report_refresh_signals();
CREATE TRIGGER emit_result_refresh_insert AFTER INSERT ON public.results
 REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION public.emit_report_refresh_signals();
CREATE TRIGGER emit_result_refresh_update AFTER UPDATE ON public.results
 REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION public.emit_report_refresh_signals();
CREATE TRIGGER emit_result_refresh_delete AFTER DELETE ON public.results
 REFERENCING OLD TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION public.emit_report_refresh_signals();

-- No hosted configuration change is made here; this is migration source only.
ALTER PUBLICATION supabase_realtime ADD TABLE public.report_refresh_signals;
