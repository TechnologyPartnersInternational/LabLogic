-- LL-07 / #41: source-row-scoped, append-only audit trail for application users.
-- Historical rows remain untouched; unknown historical tenant/actor is not guessed.
ALTER TABLE public.audit_logs ALTER COLUMN user_id DROP NOT NULL;
ALTER TABLE public.audit_logs ADD COLUMN actor_source text NOT NULL DEFAULT 'legacy'
  CHECK (actor_source IN ('legacy', 'authenticated', 'service_role', 'database', 'unattributed'));

-- No direct application writes, even from administrators. Trigger owner retains
-- the necessary insert privilege. Service/database owners remain privileged.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.audit_logs FROM PUBLIC, anon, authenticated;
DROP POLICY IF EXISTS "Admins read lab audit log" ON public.audit_logs;
CREATE POLICY "Admin and QA read own lab audit log" ON public.audit_logs
  FOR SELECT TO authenticated
  USING (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR
         (SELECT public.has_role(auth.uid(), 'qa_officer'::public.lab_role)))
  );

CREATE INDEX IF NOT EXISTS idx_audit_logs_org_created
  ON public.audit_logs (organization_id, created_at DESC, id DESC);

CREATE OR REPLACE FUNCTION public.log_audit_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  old_row jsonb;
  new_row jsonb;
  old_org uuid;
  new_org uuid;
  actor_id uuid;
  source text;
BEGIN
  -- Only attach a profile that actually exists; never impersonate a lab user.
  SELECT p.id INTO actor_id FROM public.profiles p WHERE p.id = auth.uid();
  source := CASE
    WHEN auth.role() = 'service_role' THEN 'service_role'
    WHEN actor_id IS NOT NULL THEN 'authenticated'
    WHEN auth.uid() IS NOT NULL THEN 'unattributed'
    ELSE 'database'
  END;

  IF TG_OP <> 'INSERT' THEN
    old_row := to_jsonb(OLD);
    old_org := (old_row->>'organization_id')::uuid;
  END IF;
  IF TG_OP <> 'DELETE' THEN
    new_row := to_jsonb(NEW);
    new_org := (new_row->>'organization_id')::uuid;
  END IF;

  -- Audit ownership follows the affected row, not the actor's current lab.
  -- A privileged transfer produces separate snapshots to avoid leaking the
  -- other tenant's state. NULL-org records stay invisible to lab roles.
  IF TG_OP = 'UPDATE' AND old_org IS DISTINCT FROM new_org THEN
    INSERT INTO public.audit_logs
      (entity_type, entity_id, action, user_id, actor_source, organization_id, previous_value)
    VALUES (TG_TABLE_NAME, OLD.id, 'delete', actor_id, source, old_org, old_row);
    INSERT INTO public.audit_logs
      (entity_type, entity_id, action, user_id, actor_source, organization_id, new_value)
    VALUES (TG_TABLE_NAME, NEW.id, 'create', actor_id, source, new_org, new_row);
  ELSIF TG_OP = 'INSERT' THEN
    INSERT INTO public.audit_logs
      (entity_type, entity_id, action, user_id, actor_source, organization_id, new_value)
    VALUES (TG_TABLE_NAME, NEW.id, 'create', actor_id, source, new_org, new_row);
  ELSIF TG_OP = 'DELETE' THEN
    INSERT INTO public.audit_logs
      (entity_type, entity_id, action, user_id, actor_source, organization_id, previous_value)
    VALUES (TG_TABLE_NAME, OLD.id, 'delete', actor_id, source, old_org, old_row);
  ELSIF old_row IS DISTINCT FROM new_row THEN
    INSERT INTO public.audit_logs
      (entity_type, entity_id, action, user_id, actor_source, organization_id, previous_value, new_value)
    VALUES (TG_TABLE_NAME, NEW.id, 'update', actor_id, source, new_org, old_row, new_row);
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.log_audit_change() FROM PUBLIC, anon, authenticated;

-- Keep existing results/samples triggers; extend to explicitly selected
-- analytical and workflow configuration tables. Do not log auth secrets,
-- invitation tokens, arbitrary lab_settings, or profile contents.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['projects','parameters','parameter_configs','methods',
    'calculation_rule_configs','validation_rule_configs','user_roles']
  LOOP
    EXECUTE format('CREATE TRIGGER audit_ll07_changes AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.log_audit_change()', t);
  END LOOP;
END $$;
