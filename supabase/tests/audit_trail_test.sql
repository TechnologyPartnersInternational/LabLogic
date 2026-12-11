BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();

-- Synthetic users and projects; all changes roll back.
INSERT INTO auth.users (id,email) VALUES
 ('a7100000-0000-4000-8000-000000000001','audit-admin@lab.test'),
 ('a7100000-0000-4000-8000-000000000002','audit-qa@lab.test'),
 ('a7100000-0000-4000-8000-000000000003','audit-analyst@lab.test'),
 ('b7100000-0000-4000-8000-000000000001','audit-other@lab.test');
INSERT INTO public.organizations (id,name,slug) VALUES
 ('a7100000-0000-4000-8000-000000000010','Audit A','audit-a'),
 ('b7100000-0000-4000-8000-000000000010','Audit B','audit-b');
UPDATE public.profiles SET organization_id='a7100000-0000-4000-8000-000000000010'
 WHERE id IN ('a7100000-0000-4000-8000-000000000001','a7100000-0000-4000-8000-000000000002','a7100000-0000-4000-8000-000000000003');
UPDATE public.profiles SET organization_id='b7100000-0000-4000-8000-000000000010'
 WHERE id='b7100000-0000-4000-8000-000000000001';
INSERT INTO public.user_roles (user_id,role,organization_id) VALUES
 ('a7100000-0000-4000-8000-000000000001','admin','a7100000-0000-4000-8000-000000000010'),
 ('a7100000-0000-4000-8000-000000000002','qa_officer','a7100000-0000-4000-8000-000000000010'),
 ('a7100000-0000-4000-8000-000000000003','wet_chemistry_analyst','a7100000-0000-4000-8000-000000000010'),
 ('b7100000-0000-4000-8000-000000000001','admin','b7100000-0000-4000-8000-000000000010');
INSERT INTO public.clients (id,name,organization_id) VALUES
 ('a7100000-0000-4000-8000-000000000020','Client A','a7100000-0000-4000-8000-000000000010'),
 ('b7100000-0000-4000-8000-000000000020','Client B','b7100000-0000-4000-8000-000000000010');
INSERT INTO public.projects (id,code,title,client_id,organization_id) VALUES
 ('a7100000-0000-4000-8000-000000000030','AUD-A','Original A','a7100000-0000-4000-8000-000000000020','a7100000-0000-4000-8000-000000000010'),
 ('b7100000-0000-4000-8000-000000000030','AUD-B','Original B','b7100000-0000-4000-8000-000000000020','b7100000-0000-4000-8000-000000000010');

SELECT is((SELECT actor_source FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000030' AND action='create'),'database','SQL changes are audited');
SELECT is((SELECT user_id FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000030' AND action='create'),NULL::uuid,'SQL actor is not impersonated');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"role":"authenticated","sub":"a7100000-0000-4000-8000-000000000001"}';
SELECT lives_ok($$UPDATE public.projects SET title='Revised A' WHERE id='a7100000-0000-4000-8000-000000000030'$$,'Admin can update own project');
SELECT is((SELECT previous_value->>'title' FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000030' AND action='update'),'Original A','Previous value preserved');
SELECT is((SELECT new_value->>'title' FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000030' AND action='update'),'Revised A','New value preserved');
SELECT is((SELECT user_id FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000030' AND action='update'),'a7100000-0000-4000-8000-000000000001'::uuid,'Authenticated actor recorded');
SELECT is((SELECT actor_source FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000030' AND action='update'),'authenticated','Actor source recorded');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE organization_id='b7100000-0000-4000-8000-000000000010'),0::bigint,'No foreign audit records');
SELECT throws_ok($$UPDATE public.audit_logs SET reason='altered'$$,'42501',NULL,'Admin cannot change audit');
SELECT throws_ok($$DELETE FROM public.audit_logs$$,'42501',NULL,'Admin cannot delete audit');
SELECT throws_ok($$INSERT INTO public.audit_logs(entity_type,entity_id,action,user_id) VALUES ('projects','a7100000-0000-4000-8000-000000000030','create','a7100000-0000-4000-8000-000000000001')$$,'42501',NULL,'Admin cannot forge audit');
SELECT throws_ok($$TRUNCATE public.audit_logs$$,'42501',NULL,'Admin cannot truncate audit');

SET LOCAL "request.jwt.claims" TO '{"role":"authenticated","sub":"a7100000-0000-4000-8000-000000000002"}';
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000030'),2::bigint,'QA can read own audit');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_id='b7100000-0000-4000-8000-000000000030'),0::bigint,'QA cannot read foreign audit');
SELECT throws_ok($$UPDATE public.audit_logs SET reason='altered'$$,'42501',NULL,'QA cannot change audit');
SET LOCAL "request.jwt.claims" TO '{"role":"authenticated","sub":"a7100000-0000-4000-8000-000000000003"}';
SELECT is((SELECT count(*) FROM public.audit_logs),0::bigint,'Analyst cannot read audit');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';

-- System modifications must log even with no JWT or current laboratory.
INSERT INTO public.methods(id,code,name,organization,organization_id)
 VALUES ('a7100000-0000-4000-8000-000000000040','AUD-M','Audit method','EPA','a7100000-0000-4000-8000-000000000010');
UPDATE public.methods SET name='Revised method' WHERE id='a7100000-0000-4000-8000-000000000040';
SELECT is((SELECT new_value->>'name' FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000040' AND action='update'),'Revised method','Method change audited');
-- Test transfer with independent snapshots; no new state in old lab record.
UPDATE public.methods SET organization_id='b7100000-0000-4000-8000-000000000010'
 WHERE id='a7100000-0000-4000-8000-000000000040';
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000040' AND action='delete' AND organization_id='a7100000-0000-4000-8000-000000000010' AND new_value IS NULL),1::bigint,'Old lab transfer event contains no new snapshot');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000040' AND action='create' AND organization_id='b7100000-0000-4000-8000-000000000010' AND previous_value IS NULL),1::bigint,'New lab transfer event contains no old snapshot');
SET LOCAL "request.jwt.claims" TO '{"role":"service_role"}';
UPDATE public.methods SET name='Service revision' WHERE id='a7100000-0000-4000-8000-000000000040';
SELECT is((SELECT actor_source FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000040' AND new_value->>'name'='Service revision'),'service_role','Service modification recorded');

SELECT * FROM finish();
ROLLBACK;
