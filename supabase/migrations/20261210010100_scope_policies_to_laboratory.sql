DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p') AND NOT c.relrowsecurity
  LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', r.relname);
  END LOOP;

  FOR r IN SELECT tablename, policyname FROM pg_policies WHERE schemaname = 'public'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', r.policyname, r.tablename);
  END LOOP;
END $$;

DROP POLICY IF EXISTS "Members read own lab" ON public.organizations;
CREATE POLICY "Members read own lab" ON public.organizations
  FOR SELECT TO authenticated
  USING (id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Admins update own lab" ON public.organizations;
CREATE POLICY "Admins update own lab" ON public.organizations
  FOR UPDATE TO authenticated
  USING (id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())))
  WITH CHECK (id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Read own profile or lab profiles as admin or supervisor" ON public.profiles;
CREATE POLICY "Read own profile or lab profiles as admin or supervisor" ON public.profiles
  FOR SELECT TO authenticated
  USING (
    id = auth.uid()
    OR (
      organization_id = (SELECT public.get_my_org_id())
      AND (
        (SELECT public.is_admin(auth.uid()))
        OR (SELECT public.has_role(auth.uid(), 'lab_supervisor'))
      )
    )
  );

DROP POLICY IF EXISTS "Insert own profile without a lab" ON public.profiles;
CREATE POLICY "Insert own profile without a lab" ON public.profiles
  FOR INSERT TO authenticated
  WITH CHECK (id = auth.uid() AND organization_id IS NULL);

-- get_my_org_id() still returns the pre-update lab here, so the lab cannot be changed.
DROP POLICY IF EXISTS "Update own profile within own lab" ON public.profiles;
CREATE POLICY "Update own profile within own lab" ON public.profiles
  FOR UPDATE TO authenticated
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid() AND organization_id IS NOT DISTINCT FROM (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Members read lab roles" ON public.user_roles;
CREATE POLICY "Members read lab roles" ON public.user_roles
  FOR SELECT TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Admins assign roles to lab members" ON public.user_roles;
CREATE POLICY "Admins assign roles to lab members" ON public.user_roles
  FOR INSERT TO authenticated
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND (SELECT public.is_admin(auth.uid()))
    AND user_id IN (SELECT p.id FROM public.profiles p WHERE p.organization_id = (SELECT public.get_my_org_id()))
  );

DROP POLICY IF EXISTS "Admins update lab roles" ON public.user_roles;
CREATE POLICY "Admins update lab roles" ON public.user_roles
  FOR UPDATE TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())))
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND (SELECT public.is_admin(auth.uid()))
    AND user_id IN (SELECT p.id FROM public.profiles p WHERE p.organization_id = (SELECT public.get_my_org_id()))
  );

DROP POLICY IF EXISTS "Admins remove lab roles" ON public.user_roles;
CREATE POLICY "Admins remove lab roles" ON public.user_roles
  FOR DELETE TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Members read lab clients" ON public.clients;
CREATE POLICY "Members read lab clients" ON public.clients
  FOR SELECT TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Admins and supervisors add lab clients" ON public.clients;
CREATE POLICY "Admins and supervisors add lab clients" ON public.clients
  FOR INSERT TO authenticated
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  );

DROP POLICY IF EXISTS "Admins and supervisors update lab clients" ON public.clients;
CREATE POLICY "Admins and supervisors update lab clients" ON public.clients
  FOR UPDATE TO authenticated
  USING (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  )
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  );

DROP POLICY IF EXISTS "Members read lab projects" ON public.projects;
CREATE POLICY "Members read lab projects" ON public.projects
  FOR SELECT TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Admins and supervisors add lab projects" ON public.projects;
CREATE POLICY "Admins and supervisors add lab projects" ON public.projects
  FOR INSERT TO authenticated
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  );

DROP POLICY IF EXISTS "Admins and supervisors update lab projects" ON public.projects;
CREATE POLICY "Admins and supervisors update lab projects" ON public.projects
  FOR UPDATE TO authenticated
  USING (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  )
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  );

DROP POLICY IF EXISTS "Admins delete lab projects" ON public.projects;
CREATE POLICY "Admins delete lab projects" ON public.projects
  FOR DELETE TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Members read lab samples" ON public.samples;
CREATE POLICY "Members read lab samples" ON public.samples
  FOR SELECT TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Admins and supervisors add lab samples" ON public.samples;
CREATE POLICY "Admins and supervisors add lab samples" ON public.samples
  FOR INSERT TO authenticated
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  );

DROP POLICY IF EXISTS "Admins and supervisors update lab samples" ON public.samples;
CREATE POLICY "Admins and supervisors update lab samples" ON public.samples
  FOR UPDATE TO authenticated
  USING (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  )
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  );

DROP POLICY IF EXISTS "Admins delete lab samples" ON public.samples;
CREATE POLICY "Admins delete lab samples" ON public.samples
  FOR DELETE TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Read lab results by role or own entry" ON public.results;
CREATE POLICY "Read lab results by role or own entry" ON public.results
  FOR SELECT TO authenticated
  USING (
    organization_id = (SELECT public.get_my_org_id())
    AND (
      (SELECT public.is_admin(auth.uid()))
      OR (SELECT public.has_role(auth.uid(), 'lab_supervisor'))
      OR (SELECT public.has_role(auth.uid(), 'qa_officer'))
      OR entered_by = auth.uid()
    )
  );

DROP POLICY IF EXISTS "Enter own results in lab" ON public.results;
CREATE POLICY "Enter own results in lab" ON public.results
  FOR INSERT TO authenticated
  WITH CHECK (organization_id = (SELECT public.get_my_org_id()) AND entered_by = auth.uid());

-- No WITH CHECK, so the workflow condition applies to the new row as before.
DROP POLICY IF EXISTS "Update lab results by workflow" ON public.results;
CREATE POLICY "Update lab results by workflow" ON public.results
  FOR UPDATE TO authenticated
  USING (
    organization_id = (SELECT public.get_my_org_id())
    AND (
      (entered_by = auth.uid() AND status = 'draft')
      OR ((SELECT public.has_role(auth.uid(), 'lab_supervisor')) AND status = 'pending_review')
      OR ((SELECT public.has_role(auth.uid(), 'qa_officer')) AND status = 'reviewed')
      OR (SELECT public.is_admin(auth.uid()))
    )
  );

DROP POLICY IF EXISTS "Admins delete lab results" ON public.results;
CREATE POLICY "Admins delete lab results" ON public.results
  FOR DELETE TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Members read lab validation errors" ON public.validation_errors;
CREATE POLICY "Members read lab validation errors" ON public.validation_errors
  FOR SELECT TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Members add lab validation errors" ON public.validation_errors;
CREATE POLICY "Members add lab validation errors" ON public.validation_errors
  FOR INSERT TO authenticated
  WITH CHECK (organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Members update lab validation errors" ON public.validation_errors;
CREATE POLICY "Members update lab validation errors" ON public.validation_errors
  FOR UPDATE TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()))
  WITH CHECK (organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Admins delete lab validation errors" ON public.validation_errors;
CREATE POLICY "Admins delete lab validation errors" ON public.validation_errors
  FOR DELETE TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Admins read lab audit log" ON public.audit_logs;
CREATE POLICY "Admins read lab audit log" ON public.audit_logs
  FOR SELECT TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Read own lab notifications" ON public.notifications;
CREATE POLICY "Read own lab notifications" ON public.notifications
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Notify lab members" ON public.notifications;
CREATE POLICY "Notify lab members" ON public.notifications
  FOR INSERT TO authenticated
  WITH CHECK (
    organization_id = (SELECT public.get_my_org_id())
    AND user_id IN (SELECT p.id FROM public.profiles p WHERE p.organization_id = (SELECT public.get_my_org_id()))
  );

DROP POLICY IF EXISTS "Update own lab notifications" ON public.notifications;
CREATE POLICY "Update own lab notifications" ON public.notifications
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid() AND organization_id = (SELECT public.get_my_org_id()))
  WITH CHECK (user_id = auth.uid() AND organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Delete own lab notifications" ON public.notifications;
CREATE POLICY "Delete own lab notifications" ON public.notifications
  FOR DELETE TO authenticated
  USING (user_id = auth.uid() AND organization_id = (SELECT public.get_my_org_id()));

DROP POLICY IF EXISTS "Admins manage lab invitations" ON public.pending_invitations;
CREATE POLICY "Admins manage lab invitations" ON public.pending_invitations
  FOR ALL TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())))
  WITH CHECK (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

-- Methods with no lab are a shared read-only catalogue.
DROP POLICY IF EXISTS "Members read lab and shared methods" ON public.methods;
CREATE POLICY "Members read lab and shared methods" ON public.methods
  FOR SELECT TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) OR organization_id IS NULL);

DROP POLICY IF EXISTS "Admins manage lab methods" ON public.methods;
CREATE POLICY "Admins manage lab methods" ON public.methods
  FOR ALL TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())))
  WITH CHECK (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DROP POLICY IF EXISTS "Admins and supervisors read lab compliance documents" ON public.compliance_documents;
CREATE POLICY "Admins and supervisors read lab compliance documents" ON public.compliance_documents
  FOR SELECT TO authenticated
  USING (
    organization_id = (SELECT public.get_my_org_id())
    AND ((SELECT public.is_admin(auth.uid())) OR (SELECT public.has_role(auth.uid(), 'lab_supervisor')))
  );

DROP POLICY IF EXISTS "Admins manage lab compliance documents" ON public.compliance_documents;
CREATE POLICY "Admins manage lab compliance documents" ON public.compliance_documents
  FOR ALL TO authenticated
  USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())))
  WITH CHECK (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())));

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'calculation_rule_configs',
    'departments',
    'lab_settings',
    'parameter_configs',
    'parameters',
    'test_package_parameters',
    'test_packages',
    'validation_rule_configs'
  ]
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS "Members read lab rows" ON public.%I', t);
    EXECUTE format(
      'CREATE POLICY "Members read lab rows" ON public.%I FOR SELECT TO authenticated '
      'USING (organization_id = (SELECT public.get_my_org_id()))',
      t
    );
    EXECUTE format('DROP POLICY IF EXISTS "Admins manage lab rows" ON public.%I', t);
    EXECUTE format(
      'CREATE POLICY "Admins manage lab rows" ON public.%I FOR ALL TO authenticated '
      'USING (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid()))) '
      'WITH CHECK (organization_id = (SELECT public.get_my_org_id()) AND (SELECT public.is_admin(auth.uid())))',
      t
    );
  END LOOP;
END $$;
