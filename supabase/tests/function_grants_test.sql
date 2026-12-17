BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

SELECT is(
  ARRAY(
    SELECT p.oid::regprocedure::text FROM pg_proc p
    WHERE p.pronamespace = 'public'::regnamespace
      AND p.prokind = 'f'
      AND has_function_privilege('anon', p.oid, 'EXECUTE')
      AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid AND d.deptype = 'e')
    ORDER BY 1
  ),
  ARRAY['get_invitation_by_token(text)', 'get_invitation_context(text,text)', 'get_my_org_id()', 'get_org_by_slug(text)'],
  'SEC-03: signed-out callers can run only the join and sign-in lookups and the org lookup the policies need'
);

SELECT is_empty(
  $$ SELECT pol.polname, p.oid::regprocedure FROM pg_policy pol
     JOIN pg_depend d ON d.classid = 'pg_policy'::regclass AND d.objid = pol.oid AND d.refclassid = 'pg_proc'::regclass
     JOIN pg_proc p ON p.oid = d.refobjid
     WHERE p.pronamespace = 'public'::regnamespace
       AND (0::oid = ANY (pol.polroles) OR 'anon'::regrole::oid = ANY (pol.polroles))
       AND p.oid <> 'public.is_admin(uuid)'::regprocedure
       AND NOT has_function_privilege('anon', p.oid, 'EXECUTE') $$,
  'SEC-03: policies a signed-out caller can reach only use functions it may run, apart from is_admin which is withheld on purpose'
);

SELECT ok(
  NOT has_function_privilege('authenticated', 'public.create_notification(uuid,text,text,text,uuid,text,uuid,text)', 'EXECUTE'),
  'SEC-03: signed-in users cannot call create_notification directly'
);

SELECT ok(
  has_function_privilege('authenticated', 'public.is_admin(uuid)', 'EXECUTE')
  AND has_function_privilege('authenticated', 'public.get_my_org_id()', 'EXECUTE')
  AND has_function_privilege('authenticated', 'public.accept_invitation(text,uuid)', 'EXECUTE')
  AND has_function_privilege('authenticated', 'public.register_organization(uuid,text,text,text,text,text)', 'EXECUTE'),
  'Signed-in users keep the functions the policies and pages need'
);

SELECT ok(
  has_function_privilege('service_role', 'public.create_notification(uuid,text,text,text,uuid,text,uuid,text)', 'EXECUTE')
  AND has_function_privilege('service_role', 'public.is_admin(uuid)', 'EXECUTE'),
  'The service role keeps every function'
);

INSERT INTO auth.users (id, email) VALUES
  ('c0000000-0000-0000-0000-000000000001', 'sender@grants.test'),
  ('c0000000-0000-0000-0000-000000000002', 'target@grants.test');

SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok(
  $$ SELECT public.is_admin('c0000000-0000-0000-0000-000000000001') $$,
  '42501', 'permission denied for function is_admin',
  'SEC-03: a signed-out caller cannot ask whether a user is an administrator'
);
SELECT lives_ok(
  $$ SELECT * FROM public.get_org_by_slug('no-such-lab') $$,
  'A signed-out caller can still look up a laboratory by its web name'
);
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$ SELECT public.create_notification('c0000000-0000-0000-0000-000000000002', 'Spoofed', 'Spoofed message') $$,
  '42501', 'permission denied for function create_notification',
  'SEC-03: a signed-in user cannot send a notification to any user'
);
RESET ROLE;

SELECT is(
  (SELECT count(*) FROM public.notifications WHERE user_id = 'c0000000-0000-0000-0000-000000000002'), 0::bigint,
  'SEC-03: no notification reached the target'
);

SELECT * FROM finish();
ROLLBACK;
