BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES
 ('f8100000-0000-4000-8000-000000000002','qa-a@refresh.test'),
 ('f8100000-0000-4000-8000-000000000003','qa-b@refresh.test'),
 ('f8100000-0000-4000-8000-000000000004','analyst@refresh.test'),
 ('f8100000-0000-4000-8000-000000000005','admin@refresh.test');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f8100000-0000-4000-8000-000000000001','Signal A','signal-a'),
 ('f8200000-0000-4000-8000-000000000001','Signal B','signal-b');
UPDATE public.profiles SET organization_id='f8100000-0000-4000-8000-000000000001' WHERE id IN
 ('f8100000-0000-4000-8000-000000000002','f8100000-0000-4000-8000-000000000004','f8100000-0000-4000-8000-000000000005');
UPDATE public.profiles SET organization_id='f8200000-0000-4000-8000-000000000001' WHERE id='f8100000-0000-4000-8000-000000000003';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
 ('f8100000-0000-4000-8000-000000000002','qa_officer','f8100000-0000-4000-8000-000000000001'),
 ('f8100000-0000-4000-8000-000000000003','qa_officer','f8200000-0000-4000-8000-000000000001'),
 ('f8100000-0000-4000-8000-000000000004','wet_chemistry_analyst','f8100000-0000-4000-8000-000000000001'),
 ('f8100000-0000-4000-8000-000000000005','admin','f8100000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES
 ('f8100000-0000-4000-8000-000000000006','Client A','f8100000-0000-4000-8000-000000000001'),
 ('f8200000-0000-4000-8000-000000000006','Client B','f8200000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 ('f8100000-0000-4000-8000-000000000007','SIG-A','Project A','f8100000-0000-4000-8000-000000000006','f8100000-0000-4000-8000-000000000001'),
 ('f8200000-0000-4000-8000-000000000007','SIG-B','Project B','f8200000-0000-4000-8000-000000000006','f8200000-0000-4000-8000-000000000001');
SELECT is((SELECT count(*) FROM public.report_refresh_signals WHERE project_id IN ('f8100000-0000-4000-8000-000000000007','f8200000-0000-4000-8000-000000000007')),2::bigint,'Project insert creates one bounded signal each');
CREATE TEMP TABLE signal_before AS SELECT * FROM public.report_refresh_signals WHERE project_id IN ('f8100000-0000-4000-8000-000000000007','f8200000-0000-4000-8000-000000000007');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES
 ('f8100000-0000-4000-8000-000000000008','f8100000-0000-4000-8000-000000000007','SIG-1','water',current_date,'f8100000-0000-4000-8000-000000000001'),
 ('f8100000-0000-4000-8000-000000000009','f8100000-0000-4000-8000-000000000007','SIG-2','water',current_date,'f8100000-0000-4000-8000-000000000001');
SELECT ok(EXISTS (SELECT 1 FROM public.report_refresh_signals s JOIN signal_before b USING(project_id) WHERE s.project_id='f8100000-0000-4000-8000-000000000007' AND s.revision<>b.revision),'Sample batch changes its project refresh revision');
SELECT ok(EXISTS (SELECT 1 FROM public.report_refresh_signals s JOIN signal_before b USING(project_id) WHERE s.project_id='f8200000-0000-4000-8000-000000000007' AND s.revision=b.revision),'Foreign project revision unchanged');
SELECT is((SELECT count(*) FROM public.report_refresh_signals WHERE project_id='f8100000-0000-4000-8000-000000000007'),1::bigint,'Signal cardinality does not grow with sample count');
SELECT ok(EXISTS(SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='report_refresh_signals'),'Refresh signals published');
SELECT ok(NOT has_table_privilege('anon','public.report_refresh_signals','SELECT'),'Anonymous has no signal access');
SELECT ok(NOT has_table_privilege('authenticated','public.report_refresh_signals','INSERT') AND NOT has_table_privilege('authenticated','public.report_refresh_signals','UPDATE') AND NOT has_table_privilege('authenticated','public.report_refresh_signals','DELETE'),'No client signal writes');
SELECT ok(NOT has_function_privilege('authenticated','public.emit_report_refresh_signals()','EXECUTE'),'Signal writer is trigger-only');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f8100000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.report_refresh_signals),1::bigint,'QA A receives only own laboratory signal');
SELECT is((SELECT count(*) FROM public.report_refresh_signals WHERE organization_id='f8200000-0000-4000-8000-000000000001'),0::bigint,'QA A cannot query foreign signal');
SET LOCAL "request.jwt.claims" TO '{"sub":"f8100000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.report_refresh_signals WHERE organization_id='f8200000-0000-4000-8000-000000000001'),1::bigint,'QA B receives own signal');
SELECT is((SELECT count(*) FROM public.report_refresh_signals WHERE organization_id='f8100000-0000-4000-8000-000000000001'),0::bigint,'QA B cannot query Lab A signal');
SET LOCAL "request.jwt.claims" TO '{"sub":"f8100000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.report_refresh_signals),0::bigint,'Analyst without reporting grant cannot observe project signals');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
DELETE FROM public.user_roles WHERE user_id='f8100000-0000-4000-8000-000000000002' AND role='qa_officer';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f8100000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.report_refresh_signals),0::bigint,'Existing identity loses signal read after reporting grant revoked');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SELECT * FROM finish();
ROLLBACK;
