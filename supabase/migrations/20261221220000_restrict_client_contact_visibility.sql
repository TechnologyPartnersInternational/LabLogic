-- PRJ-10 / SEC-02: enforce default-deny direct access to full client records.
-- A project and its operational instructions remain visible through their
-- existing RLS. Optional project-specific display of a client name must use
-- a separate, narrowly scoped projection, never this contact-bearing table.
-- Combined operational/reporting roles retain their independently assigned
-- authority. No changes to project access, client writes or release logic.
DROP POLICY IF EXISTS "Members read lab clients" ON public.clients;
CREATE POLICY "Authorized operational and reporting staff read lab clients"
ON public.clients FOR SELECT TO authenticated
USING (
  organization_id = (SELECT public.get_my_org_id())
  AND (
    (SELECT public.is_admin(auth.uid()))
    OR (SELECT public.has_role(auth.uid(), 'lab_supervisor'))
    OR (SELECT public.has_role(auth.uid(), 'qa_officer'))
  )
);
