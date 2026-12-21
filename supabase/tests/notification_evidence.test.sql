BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();

-- Two laboratories; one analyst inbox exceeds both the UI window and API cap.
INSERT INTO auth.users (id,email,raw_user_meta_data) VALUES
 ('f8000000-0000-4000-8000-000000000001','notification-analyst@synthetic.test','{}'),
 ('f8000000-0000-4000-8000-000000000002','notification-admin@synthetic.test','{}'),
 ('f8000000-0000-4000-8000-000000000003','notification-other@synthetic.test','{}');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f8000000-0000-4000-8000-000000000010','Synthetic notice A','synthetic-notice-a'),
 ('f8000000-0000-4000-8000-000000000011','Synthetic notice B','synthetic-notice-b');
UPDATE public.profiles SET organization_id='f8000000-0000-4000-8000-000000000010'
 WHERE id IN ('f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000002');
UPDATE public.profiles SET organization_id='f8000000-0000-4000-8000-000000000011'
 WHERE id='f8000000-0000-4000-8000-000000000003';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
 ('f8000000-0000-4000-8000-000000000001','wet_chemistry_analyst','f8000000-0000-4000-8000-000000000010'),
 ('f8000000-0000-4000-8000-000000000002','admin','f8000000-0000-4000-8000-000000000010'),
 ('f8000000-0000-4000-8000-000000000003','admin','f8000000-0000-4000-8000-000000000011');

INSERT INTO public.notifications(user_id,organization_id,title,message,read,source_user_id,link)
 SELECT 'f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010',
 'Synthetic workflow '||i,'Unchanged workflow message',i<=50,'f8000000-0000-4000-8000-000000000002','/results'
 FROM generate_series(1,1200) AS g(i);
INSERT INTO public.notifications(id,user_id,organization_id,title,message,link) VALUES
 ('f8000000-0000-4000-8000-000000000020','f8000000-0000-4000-8000-000000000002',
 'f8000000-0000-4000-8000-000000000010','Same lab admin notice','Admin only','/reports'),
 ('f8000000-0000-4000-8000-000000000021','f8000000-0000-4000-8000-000000000003',
 'f8000000-0000-4000-8000-000000000011','Other lab admin notice','Other lab only','/reports');

SELECT ok(NOT has_table_privilege('authenticated','public.notifications','INSERT'),'No direct client insert grant');
SELECT ok(NOT has_table_privilege('authenticated','public.notifications','DELETE'),'No direct client delete grant');
SELECT ok(NOT has_table_privilege('authenticated','public.notifications','TRUNCATE'),'No direct client truncate grant');
SELECT ok(NOT has_table_privilege('authenticated','public.notifications','UPDATE'),'No unrestricted table update grant');
SELECT ok(has_column_privilege('authenticated','public.notifications',c,'UPDATE'),'Client can update '||c)
 FROM unnest(ARRAY['read','dismissed']) AS a(c);
SELECT ok(NOT has_column_privilege('authenticated','public.notifications',c,'UPDATE'),'Client cannot rewrite '||c)
 FROM unnest(ARRAY['id','user_id','organization_id','title','message','type','source_user_id','entity_type','entity_id','link','created_at']) AS a(c);

SET LOCAL ROLE anon;
SET LOCAL "request.jwt.claims" TO '{"role":"anon"}';
SELECT is((SELECT count(*) FROM public.notifications),0::bigint,'Signed-out clients see no notifications');
RESET ROLE;

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f8000000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.notifications),1200::bigint,'Analyst reads only own laboratory and recipient inbox');
SELECT is((SELECT count(*) FROM public.notifications WHERE NOT dismissed AND NOT read),1150::bigint,'Exact unread count exceeds API row cap');
SELECT throws_ok($$INSERT INTO public.notifications(user_id,organization_id,title,message)
 VALUES ('f8000000-0000-4000-8000-000000000002','f8000000-0000-4000-8000-000000000010','Result Approved','Forged approval')$$,
 '42501',NULL,'Analyst cannot forge an approval for another recipient');
SELECT throws_ok($$INSERT INTO public.notifications(user_id,organization_id,title,message)
 VALUES ('f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010','Result Approved','Forged approval')$$,
 '42501',NULL,'Analyst cannot fabricate even their own workflow evidence');
SELECT throws_ok($$UPDATE public.notifications SET title='Forged approval'$$,'42501',NULL,'Analyst cannot change evidence content');
SELECT throws_ok($$UPDATE public.notifications SET link='/reports',read=true$$,'42501',NULL,'Allowed flag cannot authorize a metadata edit');
SELECT throws_ok($$DELETE FROM public.notifications$$,'42501',NULL,'Analyst cannot erase stored notifications');
SELECT is_empty($$UPDATE public.notifications SET read=true WHERE id IN
 ('f8000000-0000-4000-8000-000000000020','f8000000-0000-4000-8000-000000000021') RETURNING id$$,
 'Same-lab other recipient and cross-laboratory flags cannot be modified');
SELECT throws_ok($sql$SELECT public.update_notification_inbox_for_actor(
 'f8000000-0000-4000-8000-000000000002','f8000000-0000-4000-8000-000000000010','dismiss')$sql$,
 '42501',NULL,'Bulk inbox receipt rejects a different recipient');
SELECT throws_ok($sql$SELECT public.update_notification_inbox_for_actor(
 'f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000011','dismiss')$sql$,
 '42501',NULL,'Bulk inbox receipt rejects stale laboratory scope');
SELECT throws_ok($sql$SELECT public.update_notification_inbox_for_actor(
 'f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010','erase')$sql$,
 '22023',NULL,'Unsupported inbox action refused');
SELECT is(public.update_notification_inbox_for_actor(
 'f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010','mark_read'),
 1150::bigint,'Bulk mark-read confirms all affected rows beyond API cap');
SELECT is((SELECT count(*) FROM public.notifications WHERE NOT dismissed AND NOT read),0::bigint,'All 1150 unread rows were marked read');
SELECT is((SELECT count(*) FROM public.notifications WHERE NOT dismissed),1200::bigint,'Mark-read retains every active row');
SELECT is(public.update_notification_inbox_for_actor(
 'f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010','dismiss'),
 1200::bigint,'Bulk clear confirms every soft dismissal');
SELECT is(public.update_notification_inbox_for_actor(
 'f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010','dismiss'),
 0::bigint,'Repeat clear confirms legitimate zero');
SELECT is((SELECT count(*) FROM public.notifications WHERE NOT dismissed),0::bigint,'All 1200 active notifications dismissed');
RESET ROLE;

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f8000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.notifications WHERE NOT dismissed AND NOT read),1::bigint,'Other recipient remains unread');
SELECT throws_ok($$INSERT INTO public.notifications(user_id,organization_id,title,message)
 VALUES ('f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010','Result Approved','Forged admin approval')$$,
 '42501',NULL,'Administrator client cannot fabricate workflow evidence either');
SELECT throws_ok($$UPDATE public.notifications SET message='Rewritten by admin'$$,'42501',NULL,'Administrator client cannot rewrite workflow evidence');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';

SELECT is((SELECT count(*) FROM public.notifications
 WHERE user_id='f8000000-0000-4000-8000-000000000001' AND read AND dismissed
 AND title LIKE 'Synthetic workflow %' AND message='Unchanged workflow message'
 AND source_user_id='f8000000-0000-4000-8000-000000000002' AND link='/results'),
 1200::bigint,'Soft clear preserves all original workflow content');
SELECT is((SELECT count(*) FROM public.notifications WHERE id IN
 ('f8000000-0000-4000-8000-000000000020','f8000000-0000-4000-8000-000000000021')
 AND NOT read AND NOT dismissed),2::bigint,'Both other recipient rows remain untouched');

SET LOCAL ROLE service_role;
SELECT lives_ok($$INSERT INTO public.notifications(user_id,organization_id,title,message)
 VALUES ('f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010','Trusted service notice','Trusted synthetic fixture')$$,
 'Trusted service can still generate a notification');
RESET ROLE;

SELECT ok(NOT has_function_privilege('anon','public.update_notification_inbox_for_actor(uuid,uuid,text)','EXECUTE'),
 'Signed-out clients cannot invoke bulk action');
UPDATE public.profiles SET deactivated_at=now(),deactivated_by='f8000000-0000-4000-8000-000000000002'
 WHERE id='f8000000-0000-4000-8000-000000000001';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f8000000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT throws_ok($sql$SELECT public.update_notification_inbox_for_actor(
 'f8000000-0000-4000-8000-000000000001','f8000000-0000-4000-8000-000000000010','dismiss')$sql$,
 '42501',NULL,'Suspended actor cannot bulk-dismiss through an old session');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
