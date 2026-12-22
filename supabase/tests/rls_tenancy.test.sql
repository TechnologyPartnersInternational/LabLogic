BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT no_plan();

DO $$
DECLARE
  lab record;
  org uuid;
  admin uuid;
  analyst uuid;
BEGIN
  FOR lab IN SELECT * FROM (VALUES ('aaaaaaaa', 'a'), ('bbbbbbbb', 'b')) AS v(prefix, code)
  LOOP
    org := (lab.prefix || '-0000-4000-8000-000000000000')::uuid;
    admin := (lab.prefix || '-0000-4000-8000-000000000011')::uuid;
    analyst := (lab.prefix || '-0000-4000-8000-000000000012')::uuid;

    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
      (admin, 'admin-' || lab.code || '@lab.test', '{}'),
      (analyst, 'analyst-' || lab.code || '@lab.test', '{}');

    INSERT INTO public.organizations (id, name, slug) VALUES (org, 'Lab ' || lab.code, 'lab-' || lab.code);
    UPDATE public.profiles SET organization_id = org WHERE id IN (admin, analyst);
    INSERT INTO public.user_roles (user_id, role, organization_id) VALUES
      (admin, 'admin', org),
      (analyst, 'wet_chemistry_analyst', org);

    INSERT INTO public.clients (id, name, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c1')::uuid, 'Client ' || lab.code, org);
    INSERT INTO public.projects (id, code, title, client_id, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c2')::uuid, 'P-' || lab.code, 'Project ' || lab.code,
              (lab.prefix || '-0000-4000-8000-0000000000c1')::uuid, org);
    INSERT INTO public.samples (id, project_id, sample_id, matrix, collection_date, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c3')::uuid, (lab.prefix || '-0000-4000-8000-0000000000c2')::uuid,
              'S-' || lab.code, 'water', current_date, org);
    INSERT INTO public.methods (id, code, name, organization, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c4')::uuid, 'M-' || lab.code, 'Method ' || lab.code, 'EPA', org);
    INSERT INTO public.parameters (id, name, abbreviation, lab_section, analyte_group, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c5')::uuid, 'Parameter ' || lab.code, 'P' || lab.code,
              'wet_chemistry', 'Physico-Chemical', org);
    INSERT INTO public.parameter_configs (id, parameter_id, matrix, method_id, canonical_unit, mdl, loq, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c6')::uuid, (lab.prefix || '-0000-4000-8000-0000000000c5')::uuid,
              'water', (lab.prefix || '-0000-4000-8000-0000000000c4')::uuid, 'mg/L', 0.1, 0.5, org);
    INSERT INTO public.results (id, sample_id, parameter_config_id, entered_value, entered_by, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c7')::uuid, (lab.prefix || '-0000-4000-8000-0000000000c3')::uuid,
              (lab.prefix || '-0000-4000-8000-0000000000c6')::uuid, '1', analyst, org);
    INSERT INTO public.validation_errors (result_id, error_code, message, severity, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c7')::uuid, 'E1', 'Check value', 'warning', org);
    INSERT INTO public.departments (id, name, slug, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c8')::uuid, 'Department ' || lab.code, 'department-' || lab.code, org);
    INSERT INTO public.lab_settings (setting_key, setting_value, organization_id)
      VALUES ('test_setting_' || lab.code, 'value', org);
    INSERT INTO public.compliance_documents (document_type, name, issue_date, expiry_date, organization_id)
      VALUES ('license', 'Licence ' || lab.code, current_date, current_date + 365, org);
    INSERT INTO public.notifications (user_id, title, message, organization_id) VALUES
      (admin, 'Notice', 'For the admin', org),
      (analyst, 'Notice', 'For the analyst', org);
    INSERT INTO public.audit_logs (entity_type, entity_id, action, user_id, organization_id)
      VALUES ('projects', (lab.prefix || '-0000-4000-8000-0000000000c2')::uuid, 'create', admin, org);
    INSERT INTO public.pending_invitations (email, token, roles, invited_by, organization_id)
      VALUES ('invitee-' || lab.code || '@lab.test', 'token-' || lab.code, '[{"role": "wet_chemistry_analyst"}]', admin, org);
    INSERT INTO public.validation_rule_configs (rule_id, rule_name, category, organization_id)
      VALUES ('test_rule_' || lab.code, 'Test rule', 'test', org);
    INSERT INTO public.calculation_rule_configs (organization_id, rule_id, rule_name, category)
      VALUES (org, 'test_calculation', 'Test calculation', 'test');
    INSERT INTO public.test_packages (id, name, lab_section, matrices, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c9')::uuid, 'Package ' || lab.code, 'wet_chemistry',
              ARRAY['water']::text[], org);
    INSERT INTO public.test_package_parameters (test_package_id, parameter_id, organization_id)
      VALUES ((lab.prefix || '-0000-4000-8000-0000000000c9')::uuid, (lab.prefix || '-0000-4000-8000-0000000000c5')::uuid, org);
  END LOOP;

  INSERT INTO public.methods (id, code, name, organization)
    VALUES ('dddddddd-0000-4000-8000-0000000000c4', 'M-template', 'Starter method', 'APHA');

  INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    ('aaaaaaaa-0000-4000-8000-000000000013', 'invitee-a@lab.test', '{}'),
    ('cccccccc-0000-4000-8000-000000000011', 'newcomer@lab.test', '{}');

  -- Lab A analyst also holds an admin role recorded against Lab B.
  INSERT INTO public.user_roles (user_id, role, organization_id)
    VALUES ('aaaaaaaa-0000-4000-8000-000000000012', 'admin', 'bbbbbbbb-0000-4000-8000-000000000000');
END $$;

CREATE SCHEMA tests;
GRANT USAGE ON SCHEMA tests TO anon, authenticated;

CREATE FUNCTION tests.visible_rows(_lab uuid)
RETURNS TABLE (tbl text, foreign_rows bigint, own_rows bigint, all_rows bigint)
LANGUAGE plpgsql
AS $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'audit_logs', 'calculation_rule_configs', 'clients', 'compliance_documents', 'departments',
    'lab_settings', 'methods', 'notifications', 'parameter_configs', 'parameters',
    'pending_invitations', 'profiles', 'projects', 'results', 'samples',
    'test_package_parameters', 'test_packages', 'user_roles', 'validation_errors', 'validation_rule_configs'
  ]
  LOOP
    tbl := t;
    EXECUTE format(
      'SELECT count(*) FILTER (WHERE organization_id IS DISTINCT FROM $1), '
      'count(*) FILTER (WHERE organization_id = $1), count(*) FROM public.%I',
      t
    ) INTO foreign_rows, own_rows, all_rows USING _lab;
    RETURN NEXT;
  END LOOP;

  tbl := 'organizations';
  SELECT count(*) FILTER (WHERE o.id IS DISTINCT FROM _lab), count(*) FILTER (WHERE o.id = _lab), count(*)
    INTO foreign_rows, own_rows, all_rows
    FROM public.organizations o;
  RETURN NEXT;
END $$;

GRANT EXECUTE ON FUNCTION tests.visible_rows(uuid) TO anon, authenticated;

SELECT is_empty(
  $$SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p') AND NOT c.relrowsecurity$$,
  'SEC-01: row level security is on for every public table'
);

SELECT is(
  (SELECT count(*) FROM tests.visible_rows(NULL)),
  21::bigint,
  'SEC-01: the visibility checks cover all 21 public tables'
);

SELECT is_empty(
  $$SELECT tablename || '.' || policyname FROM pg_policies
    WHERE schemaname = 'public' AND ('anon' = ANY (roles) OR 'public' = ANY (roles))$$,
  'SEC-01: no public table policy applies to anonymous or all roles'
);

-- SEC-02 / ROLE-01: independent single-role sessions in each synthetic lab.
-- Expected cells are the approved baseline (decisions 13, 18 and 19 in #46),
-- not inferred from observed policy counts. Existing tests below retain their
-- original dual-role, registration and foreign-mutation coverage.
DO $$
DECLARE lab record; actor uuid; org uuid; dept uuid;
BEGIN
  FOR lab IN SELECT * FROM (VALUES ('aaaaaaaa','a'),('bbbbbbbb','b')) AS v(prefix,code)
  LOOP
    org := (lab.prefix || '-0000-4000-8000-000000000000')::uuid;
    dept := (lab.prefix || '-0000-4000-8000-0000000000c8')::uuid;
    INSERT INTO auth.users(id,email,raw_user_meta_data) VALUES
      ((lab.prefix || '-0000-4000-8000-000000000021')::uuid,'matrix-supervisor-'||lab.code||'@lab.test','{}'),
      ((lab.prefix || '-0000-4000-8000-000000000022')::uuid,'matrix-qa-'||lab.code||'@lab.test','{}'),
      ((lab.prefix || '-0000-4000-8000-000000000023')::uuid,'matrix-analyst-'||lab.code||'@lab.test','{}');
    UPDATE public.profiles SET organization_id=org
      WHERE id IN ((lab.prefix || '-0000-4000-8000-000000000021')::uuid,
                   (lab.prefix || '-0000-4000-8000-000000000022')::uuid,
                   (lab.prefix || '-0000-4000-8000-000000000023')::uuid);
    INSERT INTO public.user_roles(user_id,role,organization_id,department_id) VALUES
      ((lab.prefix || '-0000-4000-8000-000000000021')::uuid,'lab_supervisor',org,dept),
      ((lab.prefix || '-0000-4000-8000-000000000022')::uuid,'qa_officer',org,NULL),
      ((lab.prefix || '-0000-4000-8000-000000000023')::uuid,'wet_chemistry_analyst',org,dept);
    FOR actor IN SELECT id FROM public.profiles WHERE organization_id=org
      AND id IN ((lab.prefix || '-0000-4000-8000-000000000011')::uuid,
                 (lab.prefix || '-0000-4000-8000-000000000021')::uuid,
                 (lab.prefix || '-0000-4000-8000-000000000022')::uuid,
                 (lab.prefix || '-0000-4000-8000-000000000023')::uuid)
    LOOP
      INSERT INTO public.notifications(user_id,title,message,organization_id)
      VALUES(actor,'Synthetic matrix notice','Role matrix own notice',org);
    END LOOP;
  END LOOP;
END $$;

-- SECURITY INVOKER: inspect all selectable tenant-keyed base tables, including
-- additions after the original 21-table test. An unpopulated table contributes
-- no positive evidence. Shared catalogue rows with NULL organization are not
-- counted as another tenant. Tables with no SELECT grant are covered by grants
-- tests rather than queried through a privileged wrapper.
CREATE FUNCTION tests.foreign_matrix_rows(_lab uuid)
RETURNS TABLE(tbl text,foreign_rows bigint)
LANGUAGE plpgsql SECURITY INVOKER AS $$
DECLARE item record;
BEGIN
  FOR item IN
    SELECT c.relname
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
    JOIN pg_catalog.pg_attribute a ON a.attrelid=c.oid
    WHERE n.nspname='public' AND c.relkind IN ('r','p')
      AND a.attname='organization_id' AND NOT a.attisdropped
      AND pg_catalog.has_table_privilege(c.oid,'SELECT')
    ORDER BY c.relname
  LOOP
    tbl:=item.relname;
    EXECUTE format('SELECT count(*) FROM public.%I WHERE organization_id IS NOT NULL AND organization_id<>$1',tbl)
      INTO foreign_rows USING _lab;
    RETURN NEXT;
  END LOOP;
END $$;
GRANT EXECUTE ON FUNCTION tests.foreign_matrix_rows(uuid) TO authenticated;

-- Inventory only actual, seeded synthetic rows. A zero-row table cannot
-- establish a nonvacuous mutation check. The test owner builds this inventory,
-- but every attempted mutation below executes with the caller's real RLS.
CREATE TABLE tests.matrix_fixture_inventory (
  tbl text NOT NULL, foreign_lab uuid NOT NULL, row_count bigint NOT NULL,
  PRIMARY KEY(tbl,foreign_lab)
);
DO $$
DECLARE item record; lab uuid; n bigint;
BEGIN
  FOR item IN SELECT c.relname FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace ns ON ns.oid=c.relnamespace
    JOIN pg_catalog.pg_attribute a ON a.attrelid=c.oid
    WHERE ns.nspname='public' AND c.relkind IN ('r','p')
      AND a.attname='organization_id' AND NOT a.attisdropped
      AND a.atttypid='uuid'::regtype
  LOOP
    FOREACH lab IN ARRAY ARRAY['aaaaaaaa-0000-4000-8000-000000000000'::uuid,
                               'bbbbbbbb-0000-4000-8000-000000000000'::uuid]
    LOOP
      EXECUTE format('SELECT count(*) FROM public.%I WHERE organization_id=$1',item.relname)
        INTO n USING lab;
      IF n>0 THEN INSERT INTO tests.matrix_fixture_inventory VALUES(item.relname,lab,n); END IF;
    END LOOP;
  END LOOP;
END $$;
GRANT SELECT ON tests.matrix_fixture_inventory TO authenticated;

-- A permission error counts as refusal; an unexpected trigger, constraint or
-- query error fails the test rather than being mistaken for a safe refusal.
-- The deliberate private subtransaction rollback also protects fixtures if a
-- future policy regression lets a mutation through. No live data is involved.
CREATE FUNCTION tests.foreign_matrix_mutations(_foreign_lab uuid)
RETURNS TABLE(tbl text,changed bigint,removed bigint)
LANGUAGE plpgsql SECURITY INVOKER AS $$
DECLARE item record;
BEGIN
  FOR item IN SELECT i.tbl FROM tests.matrix_fixture_inventory i
    WHERE i.foreign_lab=_foreign_lab ORDER BY i.tbl
  LOOP
    tbl:=item.tbl;
    changed:=0;
    BEGIN
      EXECUTE format('UPDATE public.%I SET organization_id=organization_id WHERE organization_id=$1',tbl)
        USING _foreign_lab;
      GET DIAGNOSTICS changed=ROW_COUNT;
      RAISE EXCEPTION 'Rollback synthetic mutation probe' USING ERRCODE='P9011';
    EXCEPTION WHEN SQLSTATE 'P9011' THEN NULL;
      WHEN insufficient_privilege THEN changed:=0;
    END;
    removed:=0;
    BEGIN
      EXECUTE format('DELETE FROM public.%I WHERE organization_id=$1',tbl)
        USING _foreign_lab;
      GET DIAGNOSTICS removed=ROW_COUNT;
      RAISE EXCEPTION 'Rollback synthetic deletion probe' USING ERRCODE='P9011';
    EXCEPTION WHEN SQLSTATE 'P9011' THEN NULL;
      WHEN insufficient_privilege THEN removed:=0;
    END;
    RETURN NEXT;
  END LOOP;
END $$;
GRANT EXECUTE ON FUNCTION tests.foreign_matrix_mutations(uuid) TO authenticated;

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"aaaaaaaa-0000-4000-8000-000000000011","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.projects WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A admin: one own operational project');
SELECT is((SELECT count(*) FROM public.samples WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A admin: one own sample');
SELECT is((SELECT count(*) FROM public.clients WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A admin: expected commercial contact visibility');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice'),1::bigint,'SEC-02 A admin: only own notification');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A admin: own organization visible');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='bbbbbbbb-0000-4000-8000-000000000000'),0::bigint,'SEC-02 A admin: foreign organization invisible');
SELECT lives_ok($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id=auth.uid()$$,'SEC-02 A admin: own notification read receipt allowed');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice' AND user_id=auth.uid() AND read=true),1::bigint,'SEC-02 A admin: own notification receipt persisted');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id<>auth.uid() RETURNING id$$,'SEC-02 A admin: other user notification receipt refused');
SELECT cmp_ok((SELECT count(*) FROM tests.foreign_matrix_rows('aaaaaaaa-0000-4000-8000-000000000000')),'>=',20::bigint,'SEC-02 A admin: tenant-keyed read inventory is nonempty');
SELECT is(foreign_rows,0::bigint,'SEC-02 A admin: no foreign rows in '||tbl) FROM tests.foreign_matrix_rows('aaaaaaaa-0000-4000-8000-000000000000');
SELECT cmp_ok((SELECT count(*) FROM tests.matrix_fixture_inventory WHERE foreign_lab='bbbbbbbb-0000-4000-8000-000000000000'),'>=',20::bigint,'SEC-02 A admin: foreign mutation probes use populated tables');
SELECT ok(changed=0 AND removed=0,'SEC-02 A admin: cannot change or delete foreign populated '||tbl||' (changed='||changed||', deleted='||removed||')') FROM tests.foreign_matrix_mutations('bbbbbbbb-0000-4000-8000-000000000000');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden cross-tenant write' WHERE id='bbbbbbbb-0000-4000-8000-0000000000c2' RETURNING id$$,'SEC-02 A admin: foreign project change refused');
SELECT is_empty($$DELETE FROM public.samples WHERE id='bbbbbbbb-0000-4000-8000-0000000000c3' RETURNING id$$,'SEC-02 A admin: foreign sample deletion refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"aaaaaaaa-0000-4000-8000-000000000021","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.projects WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A supervisor: one own operational project');
SELECT is((SELECT count(*) FROM public.samples WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A supervisor: one own sample');
SELECT is((SELECT count(*) FROM public.clients WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A supervisor: expected commercial contact visibility');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice'),1::bigint,'SEC-02 A supervisor: only own notification');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A supervisor: own organization visible');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='bbbbbbbb-0000-4000-8000-000000000000'),0::bigint,'SEC-02 A supervisor: foreign organization invisible');
SELECT lives_ok($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id=auth.uid()$$,'SEC-02 A supervisor: own notification read receipt allowed');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice' AND user_id=auth.uid() AND read=true),1::bigint,'SEC-02 A supervisor: own notification receipt persisted');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id<>auth.uid() RETURNING id$$,'SEC-02 A supervisor: other user notification receipt refused');
SELECT cmp_ok((SELECT count(*) FROM tests.foreign_matrix_rows('aaaaaaaa-0000-4000-8000-000000000000')),'>=',20::bigint,'SEC-02 A supervisor: tenant-keyed read inventory is nonempty');
SELECT is(foreign_rows,0::bigint,'SEC-02 A supervisor: no foreign rows in '||tbl) FROM tests.foreign_matrix_rows('aaaaaaaa-0000-4000-8000-000000000000');
SELECT cmp_ok((SELECT count(*) FROM tests.matrix_fixture_inventory WHERE foreign_lab='bbbbbbbb-0000-4000-8000-000000000000'),'>=',20::bigint,'SEC-02 A supervisor: foreign mutation probes use populated tables');
SELECT ok(changed=0 AND removed=0,'SEC-02 A supervisor: cannot change or delete foreign populated '||tbl||' (changed='||changed||', deleted='||removed||')') FROM tests.foreign_matrix_mutations('bbbbbbbb-0000-4000-8000-000000000000');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden cross-tenant write' WHERE id='bbbbbbbb-0000-4000-8000-0000000000c2' RETURNING id$$,'SEC-02 A supervisor: foreign project change refused');
SELECT is_empty($$DELETE FROM public.samples WHERE id='bbbbbbbb-0000-4000-8000-0000000000c3' RETURNING id$$,'SEC-02 A supervisor: foreign sample deletion refused');
SELECT is_empty($$UPDATE public.lab_settings SET setting_value='Forbidden change' WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000' AND setting_key='test_setting_a' RETURNING setting_key$$,'SEC-02 A supervisor: administrator-only lab configuration cannot be changed');
SET LOCAL "request.jwt.claims" TO '{"sub":"aaaaaaaa-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.projects WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A qa: one own operational project');
SELECT is((SELECT count(*) FROM public.samples WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A qa: one own sample');
SELECT is((SELECT count(*) FROM public.clients WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A qa: expected commercial contact visibility');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice'),1::bigint,'SEC-02 A qa: only own notification');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A qa: own organization visible');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='bbbbbbbb-0000-4000-8000-000000000000'),0::bigint,'SEC-02 A qa: foreign organization invisible');
SELECT lives_ok($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id=auth.uid()$$,'SEC-02 A qa: own notification read receipt allowed');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice' AND user_id=auth.uid() AND read=true),1::bigint,'SEC-02 A qa: own notification receipt persisted');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id<>auth.uid() RETURNING id$$,'SEC-02 A qa: other user notification receipt refused');
SELECT cmp_ok((SELECT count(*) FROM tests.foreign_matrix_rows('aaaaaaaa-0000-4000-8000-000000000000')),'>=',20::bigint,'SEC-02 A qa: tenant-keyed read inventory is nonempty');
SELECT is(foreign_rows,0::bigint,'SEC-02 A qa: no foreign rows in '||tbl) FROM tests.foreign_matrix_rows('aaaaaaaa-0000-4000-8000-000000000000');
SELECT cmp_ok((SELECT count(*) FROM tests.matrix_fixture_inventory WHERE foreign_lab='bbbbbbbb-0000-4000-8000-000000000000'),'>=',20::bigint,'SEC-02 A qa: foreign mutation probes use populated tables');
SELECT ok(changed=0 AND removed=0,'SEC-02 A qa: cannot change or delete foreign populated '||tbl||' (changed='||changed||', deleted='||removed||')') FROM tests.foreign_matrix_mutations('bbbbbbbb-0000-4000-8000-000000000000');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden cross-tenant write' WHERE id='bbbbbbbb-0000-4000-8000-0000000000c2' RETURNING id$$,'SEC-02 A qa: foreign project change refused');
SELECT is_empty($$DELETE FROM public.samples WHERE id='bbbbbbbb-0000-4000-8000-0000000000c3' RETURNING id$$,'SEC-02 A qa: foreign sample deletion refused');
SELECT is_empty($$UPDATE public.lab_settings SET setting_value='Forbidden change' WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000' AND setting_key='test_setting_a' RETURNING setting_key$$,'SEC-02 A qa: administrator-only lab configuration cannot be changed');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden project change' WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000' RETURNING id$$,'SEC-02 A qa: analytical role alone cannot administer projects');
SET LOCAL "request.jwt.claims" TO '{"sub":"aaaaaaaa-0000-4000-8000-000000000023","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.projects WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A analyst: one own operational project');
SELECT is((SELECT count(*) FROM public.samples WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A analyst: one own sample');
SELECT is((SELECT count(*) FROM public.clients WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000'),0::bigint,'SEC-02 A analyst: expected commercial contact visibility');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice'),1::bigint,'SEC-02 A analyst: only own notification');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='aaaaaaaa-0000-4000-8000-000000000000'),1::bigint,'SEC-02 A analyst: own organization visible');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='bbbbbbbb-0000-4000-8000-000000000000'),0::bigint,'SEC-02 A analyst: foreign organization invisible');
SELECT lives_ok($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id=auth.uid()$$,'SEC-02 A analyst: own notification read receipt allowed');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice' AND user_id=auth.uid() AND read=true),1::bigint,'SEC-02 A analyst: own notification receipt persisted');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id<>auth.uid() RETURNING id$$,'SEC-02 A analyst: other user notification receipt refused');
SELECT cmp_ok((SELECT count(*) FROM tests.foreign_matrix_rows('aaaaaaaa-0000-4000-8000-000000000000')),'>=',20::bigint,'SEC-02 A analyst: tenant-keyed read inventory is nonempty');
SELECT is(foreign_rows,0::bigint,'SEC-02 A analyst: no foreign rows in '||tbl) FROM tests.foreign_matrix_rows('aaaaaaaa-0000-4000-8000-000000000000');
SELECT cmp_ok((SELECT count(*) FROM tests.matrix_fixture_inventory WHERE foreign_lab='bbbbbbbb-0000-4000-8000-000000000000'),'>=',20::bigint,'SEC-02 A analyst: foreign mutation probes use populated tables');
SELECT ok(changed=0 AND removed=0,'SEC-02 A analyst: cannot change or delete foreign populated '||tbl||' (changed='||changed||', deleted='||removed||')') FROM tests.foreign_matrix_mutations('bbbbbbbb-0000-4000-8000-000000000000');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden cross-tenant write' WHERE id='bbbbbbbb-0000-4000-8000-0000000000c2' RETURNING id$$,'SEC-02 A analyst: foreign project change refused');
SELECT is_empty($$DELETE FROM public.samples WHERE id='bbbbbbbb-0000-4000-8000-0000000000c3' RETURNING id$$,'SEC-02 A analyst: foreign sample deletion refused');
SELECT is_empty($$UPDATE public.lab_settings SET setting_value='Forbidden change' WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000' AND setting_key='test_setting_a' RETURNING setting_key$$,'SEC-02 A analyst: administrator-only lab configuration cannot be changed');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden project change' WHERE organization_id='aaaaaaaa-0000-4000-8000-000000000000' RETURNING id$$,'SEC-02 A analyst: analytical role alone cannot administer projects');
SET LOCAL "request.jwt.claims" TO '{"sub":"bbbbbbbb-0000-4000-8000-000000000011","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.projects WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B admin: one own operational project');
SELECT is((SELECT count(*) FROM public.samples WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B admin: one own sample');
SELECT is((SELECT count(*) FROM public.clients WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B admin: expected commercial contact visibility');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice'),1::bigint,'SEC-02 B admin: only own notification');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B admin: own organization visible');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='aaaaaaaa-0000-4000-8000-000000000000'),0::bigint,'SEC-02 B admin: foreign organization invisible');
SELECT lives_ok($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id=auth.uid()$$,'SEC-02 B admin: own notification read receipt allowed');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice' AND user_id=auth.uid() AND read=true),1::bigint,'SEC-02 B admin: own notification receipt persisted');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id<>auth.uid() RETURNING id$$,'SEC-02 B admin: other user notification receipt refused');
SELECT cmp_ok((SELECT count(*) FROM tests.foreign_matrix_rows('bbbbbbbb-0000-4000-8000-000000000000')),'>=',20::bigint,'SEC-02 B admin: tenant-keyed read inventory is nonempty');
SELECT is(foreign_rows,0::bigint,'SEC-02 B admin: no foreign rows in '||tbl) FROM tests.foreign_matrix_rows('bbbbbbbb-0000-4000-8000-000000000000');
SELECT cmp_ok((SELECT count(*) FROM tests.matrix_fixture_inventory WHERE foreign_lab='aaaaaaaa-0000-4000-8000-000000000000'),'>=',20::bigint,'SEC-02 B admin: foreign mutation probes use populated tables');
SELECT ok(changed=0 AND removed=0,'SEC-02 B admin: cannot change or delete foreign populated '||tbl||' (changed='||changed||', deleted='||removed||')') FROM tests.foreign_matrix_mutations('aaaaaaaa-0000-4000-8000-000000000000');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden cross-tenant write' WHERE id='aaaaaaaa-0000-4000-8000-0000000000c2' RETURNING id$$,'SEC-02 B admin: foreign project change refused');
SELECT is_empty($$DELETE FROM public.samples WHERE id='aaaaaaaa-0000-4000-8000-0000000000c3' RETURNING id$$,'SEC-02 B admin: foreign sample deletion refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"bbbbbbbb-0000-4000-8000-000000000021","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.projects WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B supervisor: one own operational project');
SELECT is((SELECT count(*) FROM public.samples WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B supervisor: one own sample');
SELECT is((SELECT count(*) FROM public.clients WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B supervisor: expected commercial contact visibility');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice'),1::bigint,'SEC-02 B supervisor: only own notification');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B supervisor: own organization visible');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='aaaaaaaa-0000-4000-8000-000000000000'),0::bigint,'SEC-02 B supervisor: foreign organization invisible');
SELECT lives_ok($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id=auth.uid()$$,'SEC-02 B supervisor: own notification read receipt allowed');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice' AND user_id=auth.uid() AND read=true),1::bigint,'SEC-02 B supervisor: own notification receipt persisted');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id<>auth.uid() RETURNING id$$,'SEC-02 B supervisor: other user notification receipt refused');
SELECT cmp_ok((SELECT count(*) FROM tests.foreign_matrix_rows('bbbbbbbb-0000-4000-8000-000000000000')),'>=',20::bigint,'SEC-02 B supervisor: tenant-keyed read inventory is nonempty');
SELECT is(foreign_rows,0::bigint,'SEC-02 B supervisor: no foreign rows in '||tbl) FROM tests.foreign_matrix_rows('bbbbbbbb-0000-4000-8000-000000000000');
SELECT cmp_ok((SELECT count(*) FROM tests.matrix_fixture_inventory WHERE foreign_lab='aaaaaaaa-0000-4000-8000-000000000000'),'>=',20::bigint,'SEC-02 B supervisor: foreign mutation probes use populated tables');
SELECT ok(changed=0 AND removed=0,'SEC-02 B supervisor: cannot change or delete foreign populated '||tbl||' (changed='||changed||', deleted='||removed||')') FROM tests.foreign_matrix_mutations('aaaaaaaa-0000-4000-8000-000000000000');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden cross-tenant write' WHERE id='aaaaaaaa-0000-4000-8000-0000000000c2' RETURNING id$$,'SEC-02 B supervisor: foreign project change refused');
SELECT is_empty($$DELETE FROM public.samples WHERE id='aaaaaaaa-0000-4000-8000-0000000000c3' RETURNING id$$,'SEC-02 B supervisor: foreign sample deletion refused');
SELECT is_empty($$UPDATE public.lab_settings SET setting_value='Forbidden change' WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000' AND setting_key='test_setting_b' RETURNING setting_key$$,'SEC-02 B supervisor: administrator-only lab configuration cannot be changed');
SET LOCAL "request.jwt.claims" TO '{"sub":"bbbbbbbb-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.projects WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B qa: one own operational project');
SELECT is((SELECT count(*) FROM public.samples WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B qa: one own sample');
SELECT is((SELECT count(*) FROM public.clients WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B qa: expected commercial contact visibility');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice'),1::bigint,'SEC-02 B qa: only own notification');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B qa: own organization visible');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='aaaaaaaa-0000-4000-8000-000000000000'),0::bigint,'SEC-02 B qa: foreign organization invisible');
SELECT lives_ok($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id=auth.uid()$$,'SEC-02 B qa: own notification read receipt allowed');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice' AND user_id=auth.uid() AND read=true),1::bigint,'SEC-02 B qa: own notification receipt persisted');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id<>auth.uid() RETURNING id$$,'SEC-02 B qa: other user notification receipt refused');
SELECT cmp_ok((SELECT count(*) FROM tests.foreign_matrix_rows('bbbbbbbb-0000-4000-8000-000000000000')),'>=',20::bigint,'SEC-02 B qa: tenant-keyed read inventory is nonempty');
SELECT is(foreign_rows,0::bigint,'SEC-02 B qa: no foreign rows in '||tbl) FROM tests.foreign_matrix_rows('bbbbbbbb-0000-4000-8000-000000000000');
SELECT cmp_ok((SELECT count(*) FROM tests.matrix_fixture_inventory WHERE foreign_lab='aaaaaaaa-0000-4000-8000-000000000000'),'>=',20::bigint,'SEC-02 B qa: foreign mutation probes use populated tables');
SELECT ok(changed=0 AND removed=0,'SEC-02 B qa: cannot change or delete foreign populated '||tbl||' (changed='||changed||', deleted='||removed||')') FROM tests.foreign_matrix_mutations('aaaaaaaa-0000-4000-8000-000000000000');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden cross-tenant write' WHERE id='aaaaaaaa-0000-4000-8000-0000000000c2' RETURNING id$$,'SEC-02 B qa: foreign project change refused');
SELECT is_empty($$DELETE FROM public.samples WHERE id='aaaaaaaa-0000-4000-8000-0000000000c3' RETURNING id$$,'SEC-02 B qa: foreign sample deletion refused');
SELECT is_empty($$UPDATE public.lab_settings SET setting_value='Forbidden change' WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000' AND setting_key='test_setting_b' RETURNING setting_key$$,'SEC-02 B qa: administrator-only lab configuration cannot be changed');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden project change' WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000' RETURNING id$$,'SEC-02 B qa: analytical role alone cannot administer projects');
SET LOCAL "request.jwt.claims" TO '{"sub":"bbbbbbbb-0000-4000-8000-000000000023","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.projects WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B analyst: one own operational project');
SELECT is((SELECT count(*) FROM public.samples WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B analyst: one own sample');
SELECT is((SELECT count(*) FROM public.clients WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000'),0::bigint,'SEC-02 B analyst: expected commercial contact visibility');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice'),1::bigint,'SEC-02 B analyst: only own notification');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='bbbbbbbb-0000-4000-8000-000000000000'),1::bigint,'SEC-02 B analyst: own organization visible');
SELECT is((SELECT count(*) FROM public.organizations WHERE id='aaaaaaaa-0000-4000-8000-000000000000'),0::bigint,'SEC-02 B analyst: foreign organization invisible');
SELECT lives_ok($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id=auth.uid()$$,'SEC-02 B analyst: own notification read receipt allowed');
SELECT is((SELECT count(*) FROM public.notifications WHERE title='Synthetic matrix notice' AND user_id=auth.uid() AND read=true),1::bigint,'SEC-02 B analyst: own notification receipt persisted');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE title='Synthetic matrix notice' AND user_id<>auth.uid() RETURNING id$$,'SEC-02 B analyst: other user notification receipt refused');
SELECT cmp_ok((SELECT count(*) FROM tests.foreign_matrix_rows('bbbbbbbb-0000-4000-8000-000000000000')),'>=',20::bigint,'SEC-02 B analyst: tenant-keyed read inventory is nonempty');
SELECT is(foreign_rows,0::bigint,'SEC-02 B analyst: no foreign rows in '||tbl) FROM tests.foreign_matrix_rows('bbbbbbbb-0000-4000-8000-000000000000');
SELECT cmp_ok((SELECT count(*) FROM tests.matrix_fixture_inventory WHERE foreign_lab='aaaaaaaa-0000-4000-8000-000000000000'),'>=',20::bigint,'SEC-02 B analyst: foreign mutation probes use populated tables');
SELECT ok(changed=0 AND removed=0,'SEC-02 B analyst: cannot change or delete foreign populated '||tbl||' (changed='||changed||', deleted='||removed||')') FROM tests.foreign_matrix_mutations('aaaaaaaa-0000-4000-8000-000000000000');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden cross-tenant write' WHERE id='aaaaaaaa-0000-4000-8000-0000000000c2' RETURNING id$$,'SEC-02 B analyst: foreign project change refused');
SELECT is_empty($$DELETE FROM public.samples WHERE id='aaaaaaaa-0000-4000-8000-0000000000c3' RETURNING id$$,'SEC-02 B analyst: foreign sample deletion refused');
SELECT is_empty($$UPDATE public.lab_settings SET setting_value='Forbidden change' WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000' AND setting_key='test_setting_b' RETURNING setting_key$$,'SEC-02 B analyst: administrator-only lab configuration cannot be changed');
SELECT is_empty($$UPDATE public.projects SET title='Forbidden project change' WHERE organization_id='bbbbbbbb-0000-4000-8000-000000000000' RETURNING id$$,'SEC-02 B analyst: analytical role alone cannot administer projects');
RESET ROLE;

SET LOCAL ROLE anon;
SET LOCAL "request.jwt.claims" TO '{"role": "anon"}';

SELECT is((SELECT count(*) FROM public.organizations), 0::bigint, 'TEN-14: anonymous callers see no laboratories');
SELECT is((SELECT sum(all_rows) FROM tests.visible_rows(NULL)), 0::numeric, 'TEN-14: anonymous callers see no rows in any table');

RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub": "cccccccc-0000-4000-8000-000000000011", "role": "authenticated"}';

SELECT is((SELECT count(*) FROM public.organizations), 0::bigint, 'TEN-14: a signed-in user without a laboratory sees no laboratories');
SELECT throws_ok(
  $$INSERT INTO public.user_roles (user_id, role) VALUES ('cccccccc-0000-4000-8000-000000000011', 'admin')$$,
  '42501', NULL, 'ROLE-10: a user without a laboratory cannot give themselves a role'
);
SELECT isnt(
  public.register_organization(_user_id => 'cccccccc-0000-4000-8000-000000000011', _org_name => 'Lab c', _org_slug => 'lab-c'),
  NULL,
  'register_organization still runs for a new user'
);
SELECT is((SELECT count(*) FROM public.organizations), 1::bigint, 'A new laboratory admin can read their own laboratory');

RESET ROLE;
SELECT is(
  (SELECT organization_id FROM public.profiles WHERE id = 'cccccccc-0000-4000-8000-000000000011'),
  (SELECT id FROM public.organizations WHERE slug = 'lab-c'),
  'register_organization still sets the profile laboratory'
);

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub": "aaaaaaaa-0000-4000-8000-000000000013", "role": "authenticated"}';
SELECT is(public.accept_invitation('token-a', 'aaaaaaaa-0000-4000-8000-000000000013'), true, 'accept_invitation still runs for an invited user');

RESET ROLE;
SELECT is(
  (SELECT organization_id FROM public.profiles WHERE id = 'aaaaaaaa-0000-4000-8000-000000000013'),
  'aaaaaaaa-0000-4000-8000-000000000000'::uuid,
  'accept_invitation still sets the profile laboratory'
);

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub": "bbbbbbbb-0000-4000-8000-000000000011", "role": "authenticated"}';

SELECT is(foreign_rows, 0::bigint, 'TEN-02: Lab B admin reads no other laboratory rows from ' || tbl)
  FROM tests.visible_rows('bbbbbbbb-0000-4000-8000-000000000000');
SELECT cmp_ok(own_rows, '>', 0::bigint, 'TEN-02: Lab B admin still reads Lab B rows from ' || tbl)
  FROM tests.visible_rows('bbbbbbbb-0000-4000-8000-000000000000');

SELECT is_empty($$UPDATE public.projects SET title = 'Changed by Lab B' WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c2' RETURNING id$$,
  'TEN-03: Lab B admin cannot change a Lab A project');
SELECT is_empty($$UPDATE public.samples SET location = 'Changed by Lab B' WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c3' RETURNING id$$,
  'TEN-03: Lab B admin cannot change a Lab A sample');
SELECT is_empty($$UPDATE public.results SET entered_value = '999' WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c7' RETURNING id$$,
  'TEN-03: Lab B admin cannot change a Lab A result');
SELECT is_empty($$UPDATE public.parameters SET name = 'Changed by Lab B' WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c5' RETURNING id$$,
  'TEN-03: Lab B admin cannot change a Lab A parameter');
SELECT is_empty($$UPDATE public.methods SET name = 'Changed by Lab B' WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c4' RETURNING id$$,
  'TEN-03: Lab B admin cannot change a Lab A method');
SELECT is_empty($$UPDATE public.methods SET name = 'Changed by Lab B' WHERE id = 'dddddddd-0000-4000-8000-0000000000c4' RETURNING id$$,
  'TEN-07: Lab B admin cannot change a starter method');

SELECT is_empty($$DELETE FROM public.results WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c7' RETURNING id$$,
  'TEN-03: Lab B admin cannot delete a Lab A result');
SELECT is_empty($$DELETE FROM public.samples WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c3' RETURNING id$$,
  'TEN-03: Lab B admin cannot delete a Lab A sample');
SELECT is_empty($$DELETE FROM public.projects WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c2' RETURNING id$$,
  'TEN-03: Lab B admin cannot delete a Lab A project');
SELECT is_empty($$DELETE FROM public.parameters WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c5' RETURNING id$$,
  'TEN-03: Lab B admin cannot delete a Lab A parameter');
SELECT is_empty($$DELETE FROM public.methods WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c4' RETURNING id$$,
  'TEN-03: Lab B admin cannot delete a Lab A method');

SELECT throws_ok(
  $$INSERT INTO public.projects (code, title, client_id, organization_id)
    VALUES ('P-b-into-a', 'Into Lab A', 'aaaaaaaa-0000-4000-8000-0000000000c1', 'aaaaaaaa-0000-4000-8000-000000000000')$$,
  '42501', NULL, 'TEN-03: Lab B admin cannot add a project to Lab A');
SELECT throws_ok(
  $$INSERT INTO public.samples (project_id, sample_id, matrix, collection_date, organization_id)
    VALUES ('aaaaaaaa-0000-4000-8000-0000000000c2', 'S-b-into-a', 'water', current_date, 'aaaaaaaa-0000-4000-8000-000000000000')$$,
  '42501', NULL, 'TEN-03: Lab B admin cannot add a sample to Lab A');
SELECT throws_ok(
  $$INSERT INTO public.results (sample_id, parameter_config_id, entered_by, organization_id)
    VALUES ('aaaaaaaa-0000-4000-8000-0000000000c3', 'bbbbbbbb-0000-4000-8000-0000000000c6',
            'bbbbbbbb-0000-4000-8000-000000000011', 'aaaaaaaa-0000-4000-8000-000000000000')$$,
  '42501', NULL, 'TEN-03: Lab B admin cannot add a result to Lab A');
SELECT throws_ok(
  $$INSERT INTO public.parameters (name, abbreviation, lab_section, analyte_group, organization_id)
    VALUES ('Into Lab A', 'IA', 'wet_chemistry', 'Physico-Chemical', 'aaaaaaaa-0000-4000-8000-000000000000')$$,
  '42501', NULL, 'TEN-03: Lab B admin cannot add a parameter to Lab A');
SELECT throws_ok(
  $$INSERT INTO public.methods (code, name, organization, organization_id)
    VALUES ('M-b-into-a', 'Into Lab A', 'EPA', 'aaaaaaaa-0000-4000-8000-000000000000')$$,
  '42501', NULL, 'TEN-03: Lab B admin cannot add a method to Lab A');
SELECT throws_ok(
  $$UPDATE public.projects SET organization_id = 'aaaaaaaa-0000-4000-8000-000000000000' WHERE id = 'bbbbbbbb-0000-4000-8000-0000000000c2'$$,
  '42501', NULL, 'TEN-03: Lab B admin cannot move a Lab B project into Lab A');
SELECT isnt_empty($$UPDATE public.projects SET title = 'Project b renamed' WHERE id = 'bbbbbbbb-0000-4000-8000-0000000000c2' RETURNING id$$,
  'TEN-03: Lab B admin can still change a Lab B project');

SELECT throws_ok(
  $$INSERT INTO public.user_roles (user_id, role) VALUES ('aaaaaaaa-0000-4000-8000-000000000012', 'admin')$$,
  '42501', NULL, 'TEN-05: Lab B admin cannot give a role to a Lab A user');
SELECT throws_ok(
  $$INSERT INTO public.user_roles (user_id, role, organization_id)
    VALUES ('aaaaaaaa-0000-4000-8000-000000000012', 'admin', 'aaaaaaaa-0000-4000-8000-000000000000')$$,
  '42501', NULL, 'TEN-05: Lab B admin cannot give a Lab A role to a Lab A user');
SELECT is_empty($$DELETE FROM public.user_roles WHERE user_id = 'aaaaaaaa-0000-4000-8000-000000000012' AND role = 'wet_chemistry_analyst' RETURNING id$$,
  'TEN-05: Lab B admin cannot remove a role from a Lab A user');
SELECT is_empty($$UPDATE public.user_roles SET role = 'qa_officer' WHERE user_id = 'aaaaaaaa-0000-4000-8000-000000000012' AND role = 'wet_chemistry_analyst' RETURNING id$$,
  'TEN-05: Lab B admin cannot change a role of a Lab A user');
SELECT lives_ok(
  $$INSERT INTO public.user_roles (user_id, role, assigned_by)
    VALUES ('bbbbbbbb-0000-4000-8000-000000000012', 'lab_supervisor', 'bbbbbbbb-0000-4000-8000-000000000011')$$,
  'TEN-05: Lab B admin can still give a role to a Lab B user');

SELECT throws_ok(
  $$UPDATE public.profiles SET organization_id = 'aaaaaaaa-0000-4000-8000-000000000000' WHERE id = 'bbbbbbbb-0000-4000-8000-000000000011'$$,
  '42501', NULL, 'TEN-08: Lab B admin cannot move their own profile into Lab A');

SELECT lives_ok(
  $$INSERT INTO public.methods (code, name, organization) VALUES ('M-b-app', 'Added by the app', 'EPA')$$,
  'A method added without a laboratory is accepted');
SELECT lives_ok(
  $$INSERT INTO public.departments (name, slug, created_by) VALUES ('Added by the app', 'added-by-app', 'bbbbbbbb-0000-4000-8000-000000000011')$$,
  'A department added without a laboratory is accepted');

SET LOCAL "request.jwt.claims" TO '{"sub": "bbbbbbbb-0000-4000-8000-000000000012", "role": "authenticated"}';

SELECT is(foreign_rows, 0::bigint, 'TEN-02: Lab B analyst reads no other laboratory rows from ' || tbl)
  FROM tests.visible_rows('bbbbbbbb-0000-4000-8000-000000000000');

SELECT throws_ok(
  $$UPDATE public.profiles SET organization_id = 'aaaaaaaa-0000-4000-8000-000000000000' WHERE id = 'bbbbbbbb-0000-4000-8000-000000000012'$$,
  '42501', NULL, 'TEN-08: Lab B analyst cannot move their own profile into Lab A');
SELECT throws_ok(
  $$UPDATE public.profiles SET organization_id = NULL WHERE id = 'bbbbbbbb-0000-4000-8000-000000000012'$$,
  '42501', NULL, 'TEN-08: Lab B analyst cannot clear their own profile laboratory');
SELECT isnt_empty($$UPDATE public.profiles SET full_name = 'Analyst b' WHERE id = 'bbbbbbbb-0000-4000-8000-000000000012' RETURNING id$$,
  'TEN-08: Lab B analyst can still edit their own name');

SELECT throws_ok(
  $$INSERT INTO public.user_roles (user_id, role) VALUES ('bbbbbbbb-0000-4000-8000-000000000012', 'admin')$$,
  '42501', NULL, 'ROLE-10: Lab B analyst cannot give themselves the admin role');
SELECT throws_ok(
  $$INSERT INTO public.user_roles (user_id, role, organization_id)
    VALUES ('bbbbbbbb-0000-4000-8000-000000000012', 'admin', 'bbbbbbbb-0000-4000-8000-000000000000')$$,
  '42501', NULL, 'ROLE-10: Lab B analyst cannot give themselves a Lab B admin role');
SELECT is_empty($$UPDATE public.user_roles SET role = 'admin' WHERE user_id = 'bbbbbbbb-0000-4000-8000-000000000012' RETURNING id$$,
  'ROLE-10: Lab B analyst cannot turn their own role into admin');

SET LOCAL "request.jwt.claims" TO '{"sub": "aaaaaaaa-0000-4000-8000-000000000012", "role": "authenticated"}';

SELECT is_empty($$DELETE FROM public.projects WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c2' RETURNING id$$,
  'TEN-05: an admin role recorded against Lab B gives no admin rights in Lab A');
SELECT is_empty($$UPDATE public.projects SET title = 'Changed' WHERE id = 'bbbbbbbb-0000-4000-8000-0000000000c2' RETURNING id$$,
  'TEN-05: an admin role recorded against Lab B gives no rights over Lab B rows to a Lab A user');
SELECT is(foreign_rows, 0::bigint, 'TEN-02: Lab A analyst reads no other laboratory rows from ' || tbl)
  FROM tests.visible_rows('aaaaaaaa-0000-4000-8000-000000000000');

RESET ROLE;

SELECT is(public.is_admin('bbbbbbbb-0000-4000-8000-000000000011'), true, 'is_admin is still true for a laboratory admin');
SELECT is(public.is_admin('aaaaaaaa-0000-4000-8000-000000000012'), false,
  'TEN-05: an admin role recorded against Lab B does not make a Lab A user an admin');
SELECT is(
  (SELECT title FROM public.projects WHERE id = 'aaaaaaaa-0000-4000-8000-0000000000c2'),
  'Project a',
  'TEN-03: the Lab A project is unchanged'
);
SELECT is(
  (SELECT organization_id FROM public.user_roles WHERE user_id = 'bbbbbbbb-0000-4000-8000-000000000012' AND role = 'lab_supervisor'),
  'bbbbbbbb-0000-4000-8000-000000000000'::uuid,
  'A role assigned without a laboratory lands in the admin''s laboratory'
);
SELECT is(
  (SELECT organization_id FROM public.methods WHERE code = 'M-b-app'),
  'bbbbbbbb-0000-4000-8000-000000000000'::uuid,
  'A method added without a laboratory lands in the caller''s laboratory'
);
SELECT is(
  (SELECT organization_id FROM public.departments WHERE slug = 'added-by-app'),
  'bbbbbbbb-0000-4000-8000-000000000000'::uuid,
  'A department added without a laboratory lands in the caller''s laboratory'
);

SELECT * FROM finish();

ROLLBACK;
