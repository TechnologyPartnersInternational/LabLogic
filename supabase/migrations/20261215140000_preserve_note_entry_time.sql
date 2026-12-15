-- #29 RES-19: a note-only draft change must not rewrite the measurement
-- entry timestamp. The earlier result workflow/RLS triggers remain authoritative.
-- Trigger ordering places this after the existing result workflow guard.
CREATE FUNCTION public.preserve_draft_note_entry_time()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $note$
BEGIN
 IF OLD.status='draft' AND NEW.status='draft'
   AND OLD.is_calculated IS NOT TRUE AND NEW.is_calculated IS NOT TRUE
   AND (to_jsonb(NEW)-ARRAY['analyst_notes','entered_at','updated_at'])
       IS NOT DISTINCT FROM (to_jsonb(OLD)-ARRAY['analyst_notes','entered_at','updated_at']) THEN
   NEW.entered_at:=OLD.entered_at;
 END IF;
 RETURN NEW;
END;
$note$;
REVOKE ALL ON FUNCTION public.preserve_draft_note_entry_time() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zzzz_preserve_draft_note_entry_time BEFORE UPDATE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.preserve_draft_note_entry_time();
