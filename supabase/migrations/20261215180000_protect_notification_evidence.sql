-- #8 DASH-06 / TEN-10: a laboratory inbox is workflow evidence, not a
-- client-authored messaging channel. Existing SECURITY DEFINER workflow
-- triggers and service maintenance remain authoritative. Browser clients
-- may change only their own read/dismissed presentation flags under RLS.
-- Preserve signed-out SELECT for the existing zero-visible-row RLS contract.
DROP POLICY IF EXISTS "Notify lab members" ON public.notifications;
DROP POLICY IF EXISTS "Delete own lab notifications" ON public.notifications;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON TABLE public.notifications FROM PUBLIC, anon, authenticated;
GRANT UPDATE (read, dismissed) ON TABLE public.notifications TO authenticated;
