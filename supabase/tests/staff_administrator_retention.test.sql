BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f1600000-0000-4000-8000-000000000001','Synthetic role lab','staff-role-lab'),
 ('f1600000-0000-4000-8000-000000000002','Other synthetic role lab','staff-role-other');
INSERT INTO auth.users(id,email) VALUES
 ('f1600000-0000-4000-8000-000000000011','role-first@synthetic.test'),
 ('f1600000-0000-4000-8000-000000000012','role-second@synthetic.test'),
 ('f1600000-0000-4000-8000-000000000013','role-other@synthetic.test'),
 ('f1600000-0000-4000-8000-000000000014','role-mismatch@synthetic.test');
UPDATE public.profiles SET organization_id='f1600000-0000-4000-8000-000000000001' WHERE id IN ('f1600000-0000-4000-8000-000000000011','f1600000-0000-4000-8000-000000000012');
UPDATE public.profiles SET organization_id='f1600000-0000-4000-8000-000000000002' WHERE id IN ('f1600000-0000-4000-8000-000000000013','f1600000-0000-4000-8000-000000000014');
INSERT INTO public.user_roles(id,user_id,role,organization_id) VALUES
 ('f1600000-0000-4000-8000-000000000021','f1600000-0000-4000-8000-000000000011','admin','f1600000-0000-4000-8000-000000000001'),
 ('f1600000-0000-4000-8000-000000000023','f1600000-0000-4000-8000-000000000013','admin','f1600000-0000-4000-8000-000000000002'),
 ('f1600000-0000-4000-8000-000000000024','f1600000-0000-4000-8000-000000000014','admin','f1600000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f1600000-0000-4000-8000-000000000011","role":"authenticated"}';
SELECT throws_ok($q$DELETE FROM public.user_roles WHERE id='f1600000-0000-4000-8000-000000000021'$q$,'LL016',NULL,'A mismatched foreign administrator does not count as a replacement');
SELECT throws_ok($q$UPDATE public.user_roles SET role='qa_officer' WHERE id='f1600000-0000-4000-8000-000000000021'$q$,'LL016',NULL,'Cannot demote the last effective administrator');
SELECT lives_ok($q$INSERT INTO public.user_roles(id,user_id,role,organization_id,assigned_by) VALUES ('f1600000-0000-4000-8000-000000000022','f1600000-0000-4000-8000-000000000012','admin','f1600000-0000-4000-8000-000000000001','f1600000-0000-4000-8000-000000000011')$q$,'An existing administrator can assign another administrator');
SELECT throws_ok($q$DELETE FROM public.user_roles WHERE id IN ('f1600000-0000-4000-8000-000000000021','f1600000-0000-4000-8000-000000000022')$q$,'LL016',NULL,'Multi-row removal cannot leave no administrator');
SELECT is((SELECT count(*) FROM public.user_roles WHERE id IN ('f1600000-0000-4000-8000-000000000021','f1600000-0000-4000-8000-000000000022')),2::bigint,'Rejected batch is atomic');
SELECT isnt_empty($q$DELETE FROM public.user_roles WHERE id='f1600000-0000-4000-8000-000000000021' RETURNING id$q$,'First administrator can remove their own role when another remains');
SELECT is(public.is_admin('f1600000-0000-4000-8000-000000000011'),false,'Former administrator loses admin authority');
SET LOCAL "request.jwt.claims" TO '{"sub":"f1600000-0000-4000-8000-000000000012","role":"authenticated"}';
SELECT throws_ok($q$DELETE FROM public.user_roles WHERE id='f1600000-0000-4000-8000-000000000022'$q$,'LL016',NULL,'New sole administrator is protected');
SELECT is_empty($q$DELETE FROM public.user_roles WHERE id='f1600000-0000-4000-8000-000000000023' RETURNING id$q$,'Other laboratory administrator cannot be removed');
RESET ROLE;
SELECT ok(NOT has_function_privilege('authenticated','public.guard_last_laboratory_administrator()','EXECUTE'),'Trigger function is not an application RPC');
SELECT * FROM finish();
ROLLBACK;
