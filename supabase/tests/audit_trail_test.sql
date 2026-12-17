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

-- Unassigned catalogue configuration allows a real administrator edit.
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES
 ('a7100000-0000-4000-8000-000000000041','AUD-MDL','Original catalogue method','Internal','a7100000-0000-4000-8000-000000000010');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,organization_id) VALUES
 ('a7100000-0000-4000-8000-000000000042','Audit parameter','AUD-P','wet_chemistry','Test','a7100000-0000-4000-8000-000000000010');
INSERT INTO public.parameter_configs(id,parameter_id,method_id,matrix,canonical_unit,mdl,loq,organization_id) VALUES
 ('a7100000-0000-4000-8000-000000000043','a7100000-0000-4000-8000-000000000042','a7100000-0000-4000-8000-000000000041','surface_water','mg/L',0.01,0.1,'a7100000-0000-4000-8000-000000000010');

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
SELECT throws_ok($q$TRUNCATE public.audit_logs$q$,'42501',NULL,'Admin cannot truncate audit');
SELECT isnt_empty($q$UPDATE public.parameter_configs SET mdl=0.02 WHERE id='a7100000-0000-4000-8000-000000000043' RETURNING id$q$,'Administrator can update unused configuration MDL');
SELECT isnt_empty($q$UPDATE public.methods SET name='Revised catalogue method' WHERE id='a7100000-0000-4000-8000-000000000041' RETURNING id$q$,'Administrator can update unused method');
SELECT lives_ok($q$INSERT INTO public.user_roles(id,user_id,role,organization_id,assigned_by) VALUES ('a7100000-0000-4000-8000-000000000044','a7100000-0000-4000-8000-000000000003','qa_officer','a7100000-0000-4000-8000-000000000010','a7100000-0000-4000-8000-000000000001')$q$,'Administrator assigns a second role to a laboratory member');
SELECT isnt_empty($q$DELETE FROM public.user_roles WHERE id='a7100000-0000-4000-8000-000000000044' RETURNING id$q$,'Administrator removes the non-admin role');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_type='parameter_configs' AND entity_id='a7100000-0000-4000-8000-000000000043' AND action='update' AND user_id=auth.uid() AND (previous_value->>'mdl')::numeric=0.01 AND (new_value->>'mdl')::numeric=0.02 AND created_at IS NOT NULL),1::bigint,'MDL audit preserves exact previous/new values, actor and timestamp');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_type='methods' AND entity_id='a7100000-0000-4000-8000-000000000041' AND action='update' AND user_id=auth.uid() AND previous_value->>'name'='Original catalogue method' AND new_value->>'name'='Revised catalogue method' AND created_at IS NOT NULL),1::bigint,'Method edit records both values and actual administrator');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_type='user_roles' AND entity_id='a7100000-0000-4000-8000-000000000044' AND action='create' AND user_id=auth.uid() AND previous_value IS NULL AND new_value->>'role'='qa_officer'),1::bigint,'Role grant is audited');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_type='user_roles' AND entity_id='a7100000-0000-4000-8000-000000000044' AND action='delete' AND user_id=auth.uid() AND new_value IS NULL AND previous_value->>'role'='qa_officer'),1::bigint,'Role revocation retains prior assignment');


SET LOCAL "request.jwt.claims" TO '{"role":"authenticated","sub":"a7100000-0000-4000-8000-000000000002"}';
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000030'),2::bigint,'QA can read own audit');
SELECT is((SELECT count(*) FROM public.audit_logs WHERE entity_id='b7100000-0000-4000-8000-000000000030'),0::bigint,'QA cannot read foreign audit');
SELECT throws_ok($q$UPDATE public.audit_logs SET reason='altered'$q$,'42501',NULL,'QA cannot change audit');
SELECT is((SELECT count(*) FROM public.read_audit_page(auth.uid(),public.get_my_org_id(),'parameter_configs','a7100000-0000-4000-8000-000000000043') WHERE action='update' AND previous_text::jsonb->>'mdl' IS NOT NULL AND (new_text::jsonb->>'mdl')::numeric=0.02),1::bigint,'QA-only viewer can retrieve the actual configuration edit evidence');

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
SET LOCAL ROLE service_role;
SET LOCAL "request.jwt.claims" TO '{"role":"service_role"}';
SELECT isnt_empty($q$UPDATE public.methods SET name='Service revision' WHERE id='a7100000-0000-4000-8000-000000000040' RETURNING id$q$,'Service role can still change a business record');
SELECT throws_ok($q$UPDATE public.audit_logs SET reason='service alteration'$q$,'42501',NULL,'Service API cannot rewrite audit evidence');
SELECT throws_ok($q$DELETE FROM public.audit_logs$q$,'42501',NULL,'Service API cannot delete audit evidence');
SELECT throws_ok($q$INSERT INTO public.audit_logs(entity_type,entity_id,action,actor_source,organization_id) VALUES ('methods','a7100000-0000-4000-8000-000000000040','update','service_role','b7100000-0000-4000-8000-000000000010')$q$,'42501',NULL,'Service API cannot forge audit evidence');
SELECT throws_ok($q$TRUNCATE public.audit_logs$q$,'42501',NULL,'Service API cannot truncate audit evidence');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT is((SELECT actor_source FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000040' AND new_value->>'name'='Service revision'),'service_role','Service modification still appended by trigger');
SELECT is((SELECT user_id FROM public.audit_logs WHERE entity_id='a7100000-0000-4000-8000-000000000040' AND new_value->>'name'='Service revision'),NULL::uuid,'Service modification does not impersonate a person');

-- More than one page, including identical timestamps. Numeric snapshots are
-- intentionally too precise for JavaScript numbers and must arrive as text.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO public.audit_logs(organization_id,entity_type,entity_id,action,actor_source,created_at,previous_value,new_value)
 SELECT 'a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099','update','database','2026-01-02T00:00:00Z',
 '{"value":1}'::jsonb,'{"value":12345678901234567890.123456789}'::jsonb FROM generate_series(1,55);
SELECT ok(NOT has_function_privilege('anon','public.read_audit_page(uuid,uuid,text,uuid,timestamptz,uuid)','EXECUTE'),'Anonymous audit RPC denied');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"role":"authenticated","sub":"a7100000-0000-4000-8000-000000000001"}';
SELECT is((SELECT count(*) FROM public.read_audit_page('a7100000-0000-4000-8000-000000000001','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099')),51::bigint,'First audit page contains 50 events plus one look-ahead');
SELECT is((SELECT new_text FROM public.read_audit_page('a7100000-0000-4000-8000-000000000001','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099') LIMIT 1),'{"value": 12345678901234567890.123456789}','Snapshot precision survives as database text');
SELECT is((
 WITH first_page AS (SELECT * FROM public.read_audit_page('a7100000-0000-4000-8000-000000000001','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099')),
 cursor_row AS (SELECT created_at,id FROM first_page ORDER BY created_at DESC,id DESC OFFSET 49 LIMIT 1)
 SELECT count(*) FROM cursor_row c CROSS JOIN LATERAL public.read_audit_page('a7100000-0000-4000-8000-000000000001','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099',c.created_at,c.id) x
),5::bigint,'Keyset cursor returns all five remaining tied-timestamp records');
SELECT is((
 WITH first_page AS (SELECT * FROM public.read_audit_page('a7100000-0000-4000-8000-000000000001','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099')),
 displayed AS (SELECT * FROM first_page ORDER BY created_at DESC,id DESC LIMIT 50),
 cursor_row AS (SELECT created_at,id FROM displayed ORDER BY created_at,id LIMIT 1),
 tail AS (SELECT x.id FROM cursor_row c CROSS JOIN LATERAL public.read_audit_page('a7100000-0000-4000-8000-000000000001','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099',c.created_at,c.id) x)
 SELECT count(DISTINCT id) FROM (SELECT id FROM displayed UNION ALL SELECT id FROM tail) combined
),55::bigint,'No duplicate or missing audit IDs across both pages');
SELECT throws_ok($q$SELECT * FROM public.read_audit_page('a7100000-0000-4000-8000-000000000001','b7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099')$q$,'42501',NULL,'Admin cannot choose another tenant');
SELECT throws_ok($q$SELECT * FROM public.read_audit_page('a7100000-0000-4000-8000-000000000002','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099')$q$,'42501',NULL,'Stale actor identity cannot fetch into the wrong cache');
SELECT throws_ok($q$SELECT * FROM public.read_audit_page('a7100000-0000-4000-8000-000000000001','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099',now(),NULL)$q$,'22023',NULL,'Incomplete pagination cursor refused');
SET LOCAL "request.jwt.claims" TO '{"role":"authenticated","sub":"a7100000-0000-4000-8000-000000000002"}';
SELECT is((SELECT count(*) FROM public.read_audit_page('a7100000-0000-4000-8000-000000000002','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099')),51::bigint,'QA-only identity can read audit history');
SET LOCAL "request.jwt.claims" TO '{"role":"authenticated","sub":"a7100000-0000-4000-8000-000000000003"}';
SELECT throws_ok($q$SELECT * FROM public.read_audit_page('a7100000-0000-4000-8000-000000000003','a7100000-0000-4000-8000-000000000010','results','a7100000-0000-4000-8000-000000000099')$q$,'42501',NULL,'Analyst cannot use audit RPC');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
