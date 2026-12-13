-- LL-06 / LL-07: atomic project release and recorded release provenance (#38).
-- No historical release is inferred or backfilled. Legacy completed projects stay frozen.
ALTER TABLE public.projects ADD COLUMN released_at timestamptz;
ALTER TABLE public.projects ADD COLUMN released_by uuid;
ALTER TABLE public.projects ADD COLUMN released_by_name text;
ALTER TABLE public.projects ADD COLUMN release_notes text;

-- Only the database-owned release RPC may write release fields or set a project
-- completed. Offline database maintenance remains privileged, not an API route.
CREATE FUNCTION public.guard_project_release_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
BEGIN
  IF current_user IN ('postgres','supabase_admin') THEN
    IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
  END IF;
  IF TG_OP <> 'INSERT' THEN
    IF OLD.status='completed' OR OLD.results_issued_date IS NOT NULL OR OLD.released_at IS NOT NULL THEN
      RAISE EXCEPTION 'Released projects require a controlled correction' USING ERRCODE='42501';
    END IF;
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  IF NEW.status='completed' OR NEW.results_issued_date IS NOT NULL
     OR NEW.released_at IS NOT NULL OR NEW.released_by IS NOT NULL
     OR NEW.released_by_name IS NOT NULL OR NEW.release_notes IS NOT NULL THEN
    RAISE EXCEPTION 'Use the authorized project release workflow' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_project_release_fields() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER guard_project_release_fields BEFORE INSERT OR UPDATE OR DELETE ON public.projects
FOR EACH ROW EXECUTE FUNCTION public.guard_project_release_fields();

-- Prevent direct release or reopening of a sample. Sample completion is not
-- evidence of analytical readiness and remains separate from project release.
CREATE FUNCTION public.guard_sample_release_status()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
BEGIN
  IF current_user IN ('postgres','supabase_admin') THEN
    IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
  END IF;
  IF TG_OP <> 'INSERT' THEN
    IF OLD.status='released' THEN
      RAISE EXCEPTION 'Released samples require a controlled correction' USING ERRCODE='42501';
    END IF;
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  IF NEW.status='released' THEN
    RAISE EXCEPTION 'Use the authorized project release workflow' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_sample_release_status() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER guard_sample_release_status BEFORE INSERT OR UPDATE OR DELETE ON public.samples
FOR EACH ROW EXECUTE FUNCTION public.guard_sample_release_status();

-- Serialize sample/result writes with the release RPC on a single parent row.
-- Security definer is necessary to lock the parent even for an analyst without
-- project UPDATE permission. Explicit tenant checks prevent cross-lab access.
-- Child identity is immutable so a write cannot move around the locked parent.
CREATE FUNCTION public.lock_project_for_child_write()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  parent_id uuid;
  child_org uuid;
  sample_key uuid;
  parent_status text;
  parent_issue_date date;
  parent_released_at timestamptz;
BEGIN
  IF TG_TABLE_NAME='samples' THEN
    IF TG_OP='UPDATE' AND (NEW.project_id IS DISTINCT FROM OLD.project_id
       OR NEW.organization_id IS DISTINCT FROM OLD.organization_id) THEN
      RAISE EXCEPTION 'Sample project and laboratory are immutable' USING ERRCODE='42501';
    END IF;
    IF TG_OP='DELETE' THEN parent_id:=OLD.project_id; child_org:=OLD.organization_id;
    ELSE parent_id:=NEW.project_id; child_org:=NEW.organization_id; END IF;
  ELSE
    IF TG_OP='UPDATE' AND (NEW.sample_id IS DISTINCT FROM OLD.sample_id
       OR NEW.organization_id IS DISTINCT FROM OLD.organization_id) THEN
      RAISE EXCEPTION 'Result sample and laboratory are immutable' USING ERRCODE='42501';
    END IF;
    IF TG_OP='DELETE' THEN sample_key:=OLD.sample_id; child_org:=OLD.organization_id;
    ELSE sample_key:=NEW.sample_id; child_org:=NEW.organization_id; END IF;
    SELECT s.project_id INTO parent_id FROM public.samples s
      WHERE s.id=sample_key AND s.organization_id IS NOT DISTINCT FROM child_org;
  END IF;
  IF auth.uid() IS NOT NULL AND (child_org IS NULL OR child_org IS DISTINCT FROM public.get_my_org_id()) THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  SELECT p.status,p.results_issued_date,p.released_at
    INTO parent_status,parent_issue_date,parent_released_at
    FROM public.projects p
    WHERE p.id=parent_id AND p.organization_id IS NOT DISTINCT FROM child_org
    FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  IF parent_status='completed' OR parent_issue_date IS NOT NULL OR parent_released_at IS NOT NULL THEN
    RAISE EXCEPTION 'Released project data is locked' USING ERRCODE='42501';
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.lock_project_for_child_write() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER lock_project_for_child_write BEFORE INSERT OR UPDATE OR DELETE ON public.samples
FOR EACH ROW EXECUTE FUNCTION public.lock_project_for_child_write();
CREATE TRIGGER lock_project_for_child_write BEFORE INSERT OR UPDATE OR DELETE ON public.results
FOR EACH ROW EXECUTE FUNCTION public.lock_project_for_child_write();

CREATE FUNCTION public.release_project(_project_id uuid, _release_notes text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  released_time timestamptz;
  actor_name text;
  project_row public.projects%ROWTYPE;
BEGIN
  -- Under READ COMMITTED the queries after acquisition of the parent lock
  -- see child writes committed by the previous lock holder. Fail closed at
  -- snapshot isolation instead of accepting potentially stale results.
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'Release requires read committed isolation' USING ERRCODE='25001';
  END IF;
  IF actor IS NULL OR lab IS NULL OR NOT (
      public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)) THEN
    RAISE EXCEPTION 'Authorized laboratory release role required' USING ERRCODE='42501';
  END IF;
  SELECT p.* INTO project_row FROM public.projects p
    WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  IF project_row.status<>'active' OR project_row.results_issued_date IS NOT NULL
     OR project_row.released_at IS NOT NULL THEN
    RAISE EXCEPTION 'Only an unreleased active project can be released' USING ERRCODE='23514';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.samples s WHERE s.project_id=_project_id)
     OR EXISTS (
       SELECT 1 FROM public.samples s WHERE s.project_id=_project_id AND (
         s.organization_id IS DISTINCT FROM lab
         OR NOT EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=s.id)
         OR EXISTS (
           SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND (
             r.organization_id IS DISTINCT FROM lab OR r.status<>'approved'
             OR nullif(btrim(r.entered_value),'') IS NULL
             OR r.entered_by IS NULL OR r.reviewed_by IS NULL OR r.reviewed_at IS NULL
             OR r.approved_by IS NULL OR r.approved_at IS NULL
             OR r.entered_by=r.reviewed_by OR r.entered_by=r.approved_by OR r.reviewed_by=r.approved_by
             OR NOT EXISTS (
               SELECT 1 FROM public.parameter_configs c WHERE c.id=r.parameter_config_id AND c.organization_id=lab
             )
           )
         )
       )
     ) THEN
    RAISE EXCEPTION 'Every sample must have complete, independently approved laboratory results' USING ERRCODE='23514';
  END IF;
  SELECT nullif(btrim(p.full_name),'') INTO actor_name FROM public.profiles p
    WHERE p.id=actor AND p.organization_id=lab;
  released_time:=clock_timestamp();
  -- Both writes and the existing audit triggers participate in this transaction.
  UPDATE public.samples SET status='released'
    WHERE project_id=_project_id AND status<>'released';
  UPDATE public.projects SET status='completed',
    results_issued_date=(released_time AT TIME ZONE 'Africa/Lagos')::date,
    released_at=released_time, released_by=actor, released_by_name=actor_name,
    release_notes=nullif(btrim(_release_notes),'')
    WHERE id=_project_id;
END;
$$;
REVOKE ALL ON FUNCTION public.release_project(uuid,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.release_project(uuid,text) TO authenticated;
