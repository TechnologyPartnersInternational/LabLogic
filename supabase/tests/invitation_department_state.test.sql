BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(14);
INSERT INTO auth.users(id,email) VALUES
 ('a1220000-0000-4000-8000-000000000001','owner@invite-dept.test'),
 ('a1220000-0000-4000-8000-000000000002','member@invite-dept.test'),
 ('a1220000-0000-4000-8000-000000000003','foreign@invite-dept.test');
INSERT INTO public.organizations(id,name,slug,created_by) VALUES
 ('a1230000-0000-4000-8000-000000000001','Invite Department Lab','invite-dept-a','a1220000-0000-4000-8000-000000000001'),
 ('a1230000-0000-4000-8000-000000000002','Other Invite Department Lab','invite-dept-b','a1220000-0000-4000-8000-000000000001');
INSERT INTO public.departments(id,name,slug,organization_id,is_active) VALUES
 ('a1240000-0000-4000-8000-000000000001','Custom Invite Department','custom-invite-a','a1230000-0000-4000-8000-000000000001',true),
 ('a1240000-0000-4000-8000-000000000002','Other Invite Department','custom-invite-b','a1230000-0000-4000-8000-000000000002',true);
INSERT INTO public.pending_invitations(email,token,roles,invited_by,organization_id) VALUES
 ('member@invite-dept.test','dept-state-token','[{"role":"qa_officer"},{"role":"wet_chemistry_analyst","department_id":"a1240000-0000-4000-8000-000000000001","department_name":"Forged name"}]',
 'a1220000-0000-4000-8000-000000000001','a1230000-0000-4000-8000-000000000001'),
 ('foreign@invite-dept.test','dept-foreign-token','[{"role":"wet_chemistry_analyst","department_id":"a1240000-0000-4000-8000-000000000002","department_name":"Forged foreign name"}]',
 'a1220000-0000-4000-8000-000000000001','a1230000-0000-4000-8000-000000000001');
UPDATE public.departments SET is_active=false WHERE id='a1240000-0000-4000-8000-000000000001';
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims','{"role":"anon"}',true);
SELECT is((SELECT roles->1->>'department_name' FROM public.get_invitation_context('dept-state-token','invite-dept-a')),
 'Custom Invite Department','Token resolves the exact department, overriding a forged label');
SELECT is((SELECT roles->0->>'department_name' FROM public.get_invitation_context('dept-state-token','invite-dept-a')),
 NULL,'Unscoped QA role has no invented department');
SELECT is((SELECT roles->0->>'department_name' FROM public.get_invitation_context('dept-foreign-token','invite-dept-a')),
 NULL,'Foreign department name and forged label are not exposed');
SELECT is_empty($check$SELECT * FROM public.get_invitation_context('dept-state-token','invite-dept-b')$check$,
 'Wrong laboratory cannot resolve invited department');
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"a1220000-0000-4000-8000-000000000002","role":"authenticated"}',true);
SELECT throws_ok($check$SELECT public.accept_invitation('dept-state-token','a1220000-0000-4000-8000-000000000002')$check$,'LL012','Invitation department is no longer active','Inactive department refuses the entire invitation');
RESET ROLE;
SELECT is((SELECT accepted_at FROM public.pending_invitations WHERE token='dept-state-token'),NULL,'Refusal does not consume token');
SELECT is((SELECT organization_id FROM public.profiles WHERE id='a1220000-0000-4000-8000-000000000002'),NULL,'Refusal does not transfer profile');
SELECT is((SELECT count(*) FROM public.user_roles WHERE user_id='a1220000-0000-4000-8000-000000000002'),0::bigint,'No partial role grant');
UPDATE public.departments SET is_active=true WHERE id='a1240000-0000-4000-8000-000000000001';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"a1220000-0000-4000-8000-000000000002","role":"authenticated"}',true);
SELECT is(public.accept_invitation('dept-state-token','a1220000-0000-4000-8000-000000000002'),true,'Still-valid token works when the intended department is restored');
SELECT is(public.accept_invitation('dept-state-token','a1220000-0000-4000-8000-000000000002'),false,'Restored invitation remains single use');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.user_roles WHERE user_id='a1220000-0000-4000-8000-000000000002' AND organization_id='a1230000-0000-4000-8000-000000000001'),2::bigint,'Both intended roles granted');
SELECT is((SELECT department_id FROM public.user_roles WHERE user_id='a1220000-0000-4000-8000-000000000002' AND role='wet_chemistry_analyst'),'a1240000-0000-4000-8000-000000000001'::uuid,'Exact active custom department granted');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"a1220000-0000-4000-8000-000000000003","role":"authenticated"}',true);
SELECT throws_ok($check$SELECT public.accept_invitation('dept-foreign-token','a1220000-0000-4000-8000-000000000003')$check$,'42501','Invitation department is not in this laboratory','Foreign department still refused');
RESET ROLE;
SELECT is((SELECT accepted_at FROM public.pending_invitations WHERE token='dept-foreign-token'),NULL,'Foreign department refusal leaves token unused');
SELECT * FROM finish();
ROLLBACK;
