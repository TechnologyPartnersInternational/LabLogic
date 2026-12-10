BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

INSERT INTO auth.users (id, email) VALUES
  ('b0000000-0000-0000-0000-000000000001', 'founder@sec03.test'),
  ('b0000000-0000-0000-0000-000000000002', 'other@sec03.test'),
  ('b0000000-0000-0000-0000-000000000003', 'member@sec03.test');

SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok(
  $$ SELECT public.register_organization('b0000000-0000-0000-0000-000000000001', 'Anon Lab', 'sec03-anon') $$,
  '42501', 'permission denied for function register_organization',
  'SEC-03: a signed-out caller cannot register a laboratory'
);
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"b0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$ SELECT public.register_organization('b0000000-0000-0000-0000-000000000001', 'Hijacked Lab', 'sec03-hijack') $$,
  '42501', 'You can only register a laboratory for your own account',
  'SEC-03: a user cannot register a laboratory for another user'
);

SELECT set_config('request.jwt.claims', '{"sub":"b0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT isnt(
  public.register_organization('b0000000-0000-0000-0000-000000000001', 'First Lab', 'sec03-first'), NULL,
  'SEC-03: a user without a laboratory can register one'
);
SELECT throws_ok(
  $$ SELECT public.register_organization('b0000000-0000-0000-0000-000000000001', 'Second Lab', 'sec03-second') $$,
  '42501', 'This account already belongs to a laboratory',
  'SEC-03: a user who already belongs to a laboratory cannot register another'
);
RESET ROLE;

SELECT results_eq(
  $$ SELECT slug FROM public.organizations WHERE created_by = 'b0000000-0000-0000-0000-000000000001' $$,
  $$ VALUES ('sec03-first'::text) $$,
  'SEC-03: only one laboratory was registered by the founder'
);
SELECT results_eq(
  $$ SELECT ur.role::text FROM public.user_roles ur JOIN public.organizations o ON o.id = ur.organization_id
     WHERE ur.user_id = 'b0000000-0000-0000-0000-000000000001' AND o.slug = 'sec03-first' $$,
  $$ VALUES ('admin'::text) $$,
  'SEC-03: the founder is the administrator of the registered laboratory'
);
SELECT is(
  (SELECT count(*) FROM public.organizations WHERE slug IN ('sec03-anon', 'sec03-hijack', 'sec03-second')), 0::bigint,
  'SEC-03: refused calls create no laboratory'
);

INSERT INTO public.user_roles (user_id, role, organization_id)
SELECT 'b0000000-0000-0000-0000-000000000003', 'lab_supervisor', id FROM public.organizations WHERE slug = 'sec03-first';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"b0000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT throws_ok(
  $$ SELECT public.register_organization('b0000000-0000-0000-0000-000000000003', 'Member Lab', 'sec03-member') $$,
  '42501', 'This account already belongs to a laboratory',
  'SEC-03: a member with a role in a laboratory cannot register another'
);
RESET ROLE;

SELECT is(
  (SELECT organization_id FROM public.profiles WHERE id = 'b0000000-0000-0000-0000-000000000003'), NULL,
  'SEC-03: the refused member keeps their profile unchanged'
);

SELECT * FROM finish();
ROLLBACK;
