BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

INSERT INTO auth.users (id, email) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'admin@lab-a.test'),
  ('a0000000-0000-0000-0000-000000000002', 'invitee@lab-a.test'),
  ('a0000000-0000-0000-0000-000000000003', 'intruder@elsewhere.test');

INSERT INTO public.organizations (id, name, slug, created_by)
VALUES ('a1000000-0000-0000-0000-000000000001', 'Lab A', 'lab-a-auth16', 'a0000000-0000-0000-0000-000000000001');

INSERT INTO public.pending_invitations (email, token, roles, invited_by, organization_id)
VALUES ('invitee@lab-a.test', 'auth16-token', '[{"role":"lab_supervisor"}]',
        'a0000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001');

SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok(
  $$ SELECT public.accept_invitation('auth16-token', 'a0000000-0000-0000-0000-000000000002') $$,
  '42501', 'permission denied for function accept_invitation',
  'AUTH-16: a signed-out caller cannot accept an invitation'
);
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT throws_ok(
  $$ SELECT public.accept_invitation('auth16-token', 'a0000000-0000-0000-0000-000000000003') $$,
  '42501', 'This invitation was sent to a different email address',
  'AUTH-16: a user with a different email cannot accept the invitation'
);
SELECT throws_ok(
  $$ SELECT public.accept_invitation('auth16-token', 'a0000000-0000-0000-0000-000000000002') $$,
  '42501', 'You can only accept an invitation for your own account',
  'AUTH-16: a user cannot accept the invitation on behalf of the invited user'
);
RESET ROLE;

SELECT is(
  (SELECT accepted_at FROM public.pending_invitations WHERE token = 'auth16-token'), NULL,
  'AUTH-16: refused attempts leave the invitation open'
);
SELECT is(
  (SELECT count(*) FROM public.user_roles WHERE user_id = 'a0000000-0000-0000-0000-000000000003'), 0::bigint,
  'AUTH-16: refused attempts give the other user no roles'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT is(
  public.accept_invitation('auth16-token', 'a0000000-0000-0000-0000-000000000002'), true,
  'AUTH-16: the invited user can accept the invitation'
);
SELECT is(
  public.accept_invitation('auth16-token', 'a0000000-0000-0000-0000-000000000002'), false,
  'AUTH-16: an invitation can be accepted only once'
);
RESET ROLE;

SELECT results_eq(
  $$ SELECT role::text, organization_id FROM public.user_roles WHERE user_id = 'a0000000-0000-0000-0000-000000000002' $$,
  $$ VALUES ('lab_supervisor', 'a1000000-0000-0000-0000-000000000001'::uuid) $$,
  'AUTH-16: the invited user gets exactly the invited role in the inviting laboratory'
);
SELECT is(
  (SELECT organization_id FROM public.profiles WHERE id = 'a0000000-0000-0000-0000-000000000002'),
  'a1000000-0000-0000-0000-000000000001'::uuid,
  'AUTH-16: the invited user joins the inviting laboratory'
);

SELECT * FROM finish();
ROLLBACK;
