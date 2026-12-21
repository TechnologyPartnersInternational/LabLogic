-- #16 ROLE-12: the last effective administrator cannot be removed by
-- a direct role DELETE or UPDATE, including a multi-row request.
-- Existing historical/mismatched role rows are not rewritten.
CREATE OR REPLACE FUNCTION public.guard_last_laboratory_administrator()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.role <> 'admin' OR OLD.organization_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = OLD.user_id AND p.organization_id = OLD.organization_id)
  THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;

  -- A valid admin replacement in the same laboratory retains the invariant.
  IF TG_OP = 'UPDATE' THEN
    IF NEW.role = 'admin' AND NEW.organization_id = OLD.organization_id
       AND EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = NEW.user_id AND p.organization_id = OLD.organization_id)
    THEN RETURN NEW; END IF;
  END IF;

  -- Serialize destructive admin-role operations per laboratory. At READ
  -- COMMITTED the subsequent volatile trigger query gets a fresh snapshot
  -- after lock acquisition. Refuse other isolation levels rather than
  -- relying on a potentially stale transaction snapshot.
  IF pg_catalog.current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION USING ERRCODE = 'LL016', MESSAGE = 'Administrator removal requires a current laboratory assignment check.';
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('lablogic:last-admin:' || OLD.organization_id::text, 0));
  IF NOT EXISTS (
    SELECT 1 FROM public.user_roles ur
    JOIN public.profiles p ON p.id = ur.user_id AND p.organization_id = ur.organization_id
    WHERE ur.organization_id = OLD.organization_id AND ur.role = 'admin' AND ur.id <> OLD.id
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'LL016', MESSAGE = 'The laboratory must retain at least one administrator.';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_last_laboratory_administrator() FROM PUBLIC, anon, authenticated, service_role;
DROP TRIGGER IF EXISTS guard_last_laboratory_administrator ON public.user_roles;
CREATE TRIGGER guard_last_laboratory_administrator
BEFORE DELETE OR UPDATE OF role, user_id, organization_id ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION public.guard_last_laboratory_administrator();
