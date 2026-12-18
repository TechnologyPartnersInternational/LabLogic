BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(17);
INSERT INTO auth.users(id,email) VALUES
('a1200000-0000-0000-0000-000000000001','owner@invite.test'),
('a1200000-0000-0000-0000-000000000002','existing@invite.test'),
('a1200000-0000-0000-0000-000000000003','other@invite.test'),
('a1200000-0000-0000-0000-000000000004','new@invite.test');
INSERT INTO public.organizations(id,name,slug,created_by) VALUES
('a1210000-0000-0000-0000-000000000001','Lab <A> & Co','invite-a','a1200000-0000-0000-0000-000000000001'),
('a1210000-0000-0000-0000-000000000002','Lab B','invite-b','a1200000-0000-0000-0000-000000000003');
UPDATE public.profiles SET organization_id='a1210000-0000-0000-0000-000000000001' WHERE id IN ('a1200000-0000-0000-0000-000000000001','a1200000-0000-0000-0000-000000000002');
UPDATE public.profiles SET organization_id='a1210000-0000-0000-0000-000000000002' WHERE id='a1200000-0000-0000-0000-000000000003';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
('a1200000-0000-0000-0000-000000000003','admin','a1210000-0000-0000-0000-000000000002');
INSERT INTO public.pending_invitations(email,token,roles,invited_by,organization_id,expires_at) VALUES
('existing@invite.test','existing-token','[{"role":"qa_officer"}]','a1200000-0000-0000-0000-000000000001','a1210000-0000-0000-0000-000000000001',now()+interval '1 day'),
('other@invite.test','other-token','[{"role":"qa_officer"}]','a1200000-0000-0000-0000-000000000001','a1210000-0000-0000-0000-000000000001',now()+interval '1 day'),
('new@invite.test','new-token','[{"role":"qa_officer"}]','a1200000-0000-0000-0000-000000000001','a1210000-0000-0000-0000-000000000001',now()+interval '1 day'),
('expired@invite.test','expired-token','[{"role":"qa_officer"}]','a1200000-0000-0000-0000-000000000001','a1210000-0000-0000-0000-000000000001',now()-interval '1 day'),
('cancel@invite.test','cancel-token','[{"role":"qa_officer"}]','a1200000-0000-0000-0000-000000000001','a1210000-0000-0000-0000-000000000001',now()+interval '1 day');
DELETE FROM public.pending_invitations WHERE token='cancel-token';
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims','{"role":"anon"}',true);
SELECT is((SELECT name FROM public.get_invitation_context('existing-token','invite-a')),'Lab <A> & Co','Literal laboratory name');
SELECT is((SELECT slug FROM public.get_invitation_context('existing-token')),'invite-a','Legacy link resolves token laboratory');
SELECT is_empty($$SELECT * FROM public.get_invitation_context('existing-token','invite-b')$$,'Slug mismatch reveals no invitation');
SELECT is_empty($$SELECT * FROM public.get_invitation_context('expired-token')$$,'Expired token unavailable');
SELECT is_empty($$SELECT * FROM public.get_invitation_context('cancel-token')$$,'Cancelled token unavailable');
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"a1200000-0000-0000-0000-000000000003","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.accept_invitation('other-token','a1200000-0000-0000-0000-000000000003')$$,'42501','Account belongs to another laboratory or invitation has no laboratory','Existing member cannot silently change laboratory');
RESET ROLE;
SELECT is((SELECT organization_id FROM public.profiles WHERE id='a1200000-0000-0000-0000-000000000003'),'a1210000-0000-0000-0000-000000000002'::uuid,'Old membership remains intact');
SELECT is((SELECT accepted_at FROM public.pending_invitations WHERE token='other-token'),NULL,'Refused invitation remains open');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"a1200000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT is(public.accept_invitation('existing-token','a1200000-0000-0000-0000-000000000002'),true,'Existing same-lab account can accept');
SELECT is(public.accept_invitation('existing-token','a1200000-0000-0000-0000-000000000002'),false,'Cannot accept twice');
SELECT is_empty($$SELECT * FROM public.get_invitation_context('existing-token')$$,'Used token unavailable');
SELECT set_config('request.jwt.claims','{"sub":"a1200000-0000-0000-0000-000000000004","role":"authenticated"}',true);
SELECT is(public.accept_invitation('new-token','a1200000-0000-0000-0000-000000000004'),true,'Existing unassigned or newly confirmed account can join');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.user_roles WHERE user_id='a1200000-0000-0000-0000-000000000004' AND role='qa_officer' AND organization_id='a1210000-0000-0000-0000-000000000001'),1::bigint,'Exact invited role assigned');
-- The invitation edge reserves through the authenticated user's current RLS
-- context; a service-role insert would bypass these checks.
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
('a1200000-0000-0000-0000-000000000001','admin','a1210000-0000-0000-0000-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"a1200000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT lives_ok($invite$INSERT INTO public.pending_invitations(email,token,roles,invited_by,organization_id)
 VALUES('newstaff@invite.test','caller-reserved','[{"role":"qa_officer"}]','a1200000-0000-0000-0000-000000000001','a1210000-0000-0000-0000-000000000001') RETURNING id$invite$,'Current administrator can reserve an invitation under RLS');
SELECT throws_ok($invite$INSERT INTO public.pending_invitations(email,token,roles,invited_by,organization_id)
 VALUES('newstaff@invite.test','foreign-reservation','[{"role":"qa_officer"}]','a1200000-0000-0000-0000-000000000001','a1210000-0000-0000-0000-000000000002')$invite$,'42501',NULL,'Administrator cannot reserve an invitation for another laboratory');
SELECT set_config('request.jwt.claims','{"sub":"a1200000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT throws_ok($invite$INSERT INTO public.pending_invitations(email,token,roles,invited_by,organization_id)
 VALUES('newstaff@invite.test','nonadmin-reservation','[{"role":"qa_officer"}]','a1200000-0000-0000-0000-000000000002','a1210000-0000-0000-0000-000000000001')$invite$,'42501',NULL,'Nonadministrator cannot reserve an invitation');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.pending_invitations WHERE token IN ('caller-reserved','foreign-reservation','nonadmin-reservation')),1::bigint,'Only authorized reservation persisted');
SELECT * FROM finish();
ROLLBACK;
