BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES ('f6000000-0000-4000-8000-000000000002','admin@workflow.test'),('f6000000-0000-4000-8000-000000000003','analyst@workflow.test'),('f6000000-0000-4000-8000-000000000004','supervisor@workflow.test'),('f6000000-0000-4000-8000-000000000005','qa@workflow.test'),('f6000000-0000-4000-8000-000000000006','other@workflow.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6000000-0000-4000-8000-000000000001','Workflow Lab','workflow-lab');
UPDATE public.profiles SET organization_id='f6000000-0000-4000-8000-000000000001' WHERE id IN ('f6000000-0000-4000-8000-000000000002','f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000004','f6000000-0000-4000-8000-000000000005','f6000000-0000-4000-8000-000000000006');
INSERT INTO public.departments(id,name,slug,organization_id) VALUES ('f6000000-0000-4000-8000-000000000007','Custom A','custom-a','f6000000-0000-4000-8000-000000000001'),('f6000000-0000-4000-8000-000000000008','Custom B','custom-b','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES
 ('f6000000-0000-4000-8000-000000000002','admin',NULL,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000003','wet_chemistry_analyst','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000003','lab_supervisor','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000004','lab_supervisor','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000004','qa_officer',NULL,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000005','qa_officer',NULL,'f6000000-0000-4000-8000-000000000001'),
 ('f6000000-0000-4000-8000-000000000006','wet_chemistry_analyst','f6000000-0000-4000-8000-000000000008','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.clients(id,name,organization_id) VALUES ('f6000000-0000-4000-8000-000000000009','Client','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000010','WF-1','Workflow','f6000000-0000-4000-8000-000000000009','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000010','WF-S1','water',current_date,'f6000000-0000-4000-8000-000000000001');
INSERT INTO public.methods(id,code,name,organization,organization_id) VALUES ('f6000000-0000-4000-8000-000000000012','WF-M','Method','EPA','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameters(id,name,abbreviation,lab_section,analyte_group,department_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000013','Workflow parameter','WF-P','wet_chemistry','Physico-Chemical','f6000000-0000-4000-8000-000000000007','f6000000-0000-4000-8000-000000000001');
INSERT INTO public.parameter_configs(id,parameter_id,matrix,method_id,canonical_unit,mdl,loq,significant_figures,organization_id) VALUES ('f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000013','water','f6000000-0000-4000-8000-000000000012','mg/L',0.1,0.5,3,'f6000000-0000-4000-8000-000000000001');
UPDATE public.profiles SET full_name='Synthetic Release Officer' WHERE id='f6000000-0000-4000-8000-000000000002';
UPDATE public.profiles SET full_name='Synthetic QA Approver' WHERE id='f6000000-0000-4000-8000-000000000005';
-- #8: second lab administrator and an unrelated department supervisor.
INSERT INTO auth.users(id,email) VALUES ('f6000000-0000-4000-8000-000000000022','external@workflow.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f6000000-0000-4000-8000-000000000021','External Lab','workflow-external');
UPDATE public.profiles SET organization_id='f6000000-0000-4000-8000-000000000021' WHERE id='f6000000-0000-4000-8000-000000000022';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f6000000-0000-4000-8000-000000000022','admin','f6000000-0000-4000-8000-000000000021');
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES ('f6000000-0000-4000-8000-000000000006','lab_supervisor','f6000000-0000-4000-8000-000000000008','f6000000-0000-4000-8000-000000000001');

-- REV-15: the combined catalogue lookup must preserve missing-reference and
-- nullable lookup behavior. The existing role, released-project, calculated
-- method, cancellation, concurrency and matrix tests exercise real writes.
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011',NULL,true)$q$,$q$VALUES(false,false,false)$q$,'Missing configuration cannot authorize workflow');
SELECT results_eq($q$SELECT open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound(NULL,'f6000000-0000-4000-8000-000000000014',true)$q$,$q$VALUES(false,false,false)$q$,'Missing sample cannot authorize workflow');
SELECT results_eq($q$SELECT open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000099',true)$q$,$q$VALUES(false,false,false)$q$,'Nonexistent configuration cannot authorize workflow');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';

-- #35: context helper returns only same-laboratory workflow predicates.
SELECT ok(NOT has_function_privilege('anon','public.result_workflow_context(uuid,uuid)','EXECUTE'),'Anonymous workflow context forbidden');
SELECT ok(NOT has_function_privilege('anon','public.result_workflow_context_bound(uuid,uuid,boolean)','EXECUTE'),'Anonymous bound workflow context forbidden');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (true,false)$q$,'Workflow context actor 002');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Workflow context actor 002');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Workflow context actor 002');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (true,false)$q$,'Workflow context actor 003');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Workflow context actor 003');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Workflow context actor 003');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (true,false)$q$,'Workflow context actor 004');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Workflow context actor 004');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Workflow context actor 004');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (true,false)$q$,'Workflow context actor 005');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Workflow context actor 005');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Workflow context actor 005');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (true,false)$q$,'Workflow context actor 006');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Workflow context actor 006');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Workflow context actor 006');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (false,false)$q$,'Workflow context actor 022');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Workflow context actor 022');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Workflow context actor 022');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('00000000-0000-0000-0000-000000000000','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (false,false)$q$,'Unknown sample returns no context');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('00000000-0000-0000-0000-000000000000','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('00000000-0000-0000-0000-000000000000','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Unknown sample returns no context');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('00000000-0000-0000-0000-000000000000','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Unknown sample returns no context');
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','00000000-0000-0000-0000-000000000000')$q$,$q$VALUES (false,false)$q$,'Unknown config returns no context');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','00000000-0000-0000-0000-000000000000',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('00000000-0000-0000-0000-000000000000',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','00000000-0000-0000-0000-000000000000') c$q$,'Bound parity: Unknown config returns no context');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','00000000-0000-0000-0000-000000000000',false)),false,'Bound optional supervisor check: Unknown config returns no context');
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context(NULL,'f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (false,false)$q$,'Null sample returns no context');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound(NULL,'f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context(NULL,'f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Null sample returns no context');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound(NULL,'f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Null sample returns no context');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';

-- #35: compare optimized authorization with the pre-change invoker predicate.
CREATE FUNCTION public.test_invoker_department_role(_config uuid, _supervisor boolean)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public, pg_temp
AS $parity$
 SELECT EXISTS (
   SELECT 1 FROM public.parameter_configs c
   JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
   JOIN public.user_roles ur ON ur.organization_id=c.organization_id AND ur.user_id=auth.uid()
   WHERE c.id=_config AND c.organization_id=public.get_my_org_id()
   AND (CASE WHEN _supervisor THEN ur.role='lab_supervisor'
        ELSE ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst') END)
   AND (
     (p.department_id IS NOT NULL AND ur.department_id=p.department_id
       AND EXISTS (SELECT 1 FROM public.departments d WHERE d.id=p.department_id AND d.organization_id=c.organization_id))
     OR (p.department_id IS NULL AND ur.department_id IS NULL
       AND (ur.lab_section=p.lab_section OR (NOT _supervisor AND ur.lab_section IS NULL
         AND ur.role::text=p.lab_section::text || '_analyst')))
   )
 )
$parity$;
REVOKE ALL ON FUNCTION public.test_invoker_department_role(uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.test_invoker_department_role(uuid,boolean) TO authenticated;
SELECT ok(NOT has_function_privilege('anon','public.result_department_role(uuid,boolean)','EXECUTE'),'Anonymous department check forbidden');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),false,'Department assignment actor 002, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',false),'Invoker parity actor 002, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Department assignment actor 002, supervisor=true');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',true),'Invoker parity actor 002, supervisor=true');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),true,'Department assignment actor 003, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',false),'Invoker parity actor 003, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),true,'Department assignment actor 003, supervisor=true');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',true),'Invoker parity actor 003, supervisor=true');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),false,'Department assignment actor 004, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',false),'Invoker parity actor 004, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),true,'Department assignment actor 004, supervisor=true');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',true),'Invoker parity actor 004, supervisor=true');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),false,'Department assignment actor 005, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',false),'Invoker parity actor 005, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Department assignment actor 005, supervisor=true');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',true),'Invoker parity actor 005, supervisor=true');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),false,'Department assignment actor 006, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',false),'Invoker parity actor 006, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Department assignment actor 006, supervisor=true');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',true),'Invoker parity actor 006, supervisor=true');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),false,'Department assignment actor 022, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',false),'Invoker parity actor 022, supervisor=false');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Department assignment actor 022, supervisor=true');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',true),'Invoker parity actor 022, supervisor=true');
SELECT is(public.result_department_role('ffffffff-ffff-4fff-8fff-ffffffffffff',true),false,'Unknown configuration denied');
SELECT is(public.result_department_role(NULL,true),false,'Missing configuration denied');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
SET LOCAL ROLE authenticated;
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Missing actor denied');
RESET ROLE;

SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status) VALUES ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000002','f6000000-0000-4000-8000-000000000001','approved')$$,'42501',NULL,'Cannot insert an approved blank result');
SELECT lives_ok($$INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id) VALUES ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014','f6000000-0000-4000-8000-000000000002','f6000000-0000-4000-8000-000000000001')$$,'Admin creates an empty registration placeholder');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT is_empty($$UPDATE public.results SET entered_value='99',entered_by='f6000000-0000-4000-8000-000000000006' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Unassigned department cannot claim a placeholder');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),1::bigint,'Assigned custom-department analyst sees empty placeholder');
SELECT throws_ok($$UPDATE public.results SET status='approved' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Analyst cannot skip workflow');
SELECT isnt_empty($$UPDATE public.results SET entered_value='1.2',canonical_value=1.2,entered_by='f6000000-0000-4000-8000-000000000003' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Assigned analyst claims placeholder');
SELECT throws_ok($$UPDATE public.results SET reviewed_by='f6000000-0000-4000-8000-000000000005' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Analyst cannot forge reviewer on draft');
-- #27: exercise atomic measured draft save with existing synthetic actor and row.
SELECT is(public.save_draft_results('f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object(
  'id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),
  'patch',jsonb_build_object('analyst_notes','batch note')))),1,'Assigned analyst saves draft atomically');
SELECT throws_ok($$SELECT public.save_draft_results('f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object(
  'id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt','2000-01-01T00:00:00Z',
  'patch',jsonb_build_object('analyst_notes','stale'))))$$,'PT409',NULL,'Stale editor rejected');
SELECT throws_ok($$SELECT public.save_draft_results('f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object(
  'id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),
  'patch',jsonb_build_object('analyst_notes','must roll back')),jsonb_build_object(
  'id','ffffffff-ffff-4fff-8fff-ffffffffffff','expectedUpdatedAt','2000-01-01T00:00:00Z',
  'patch',jsonb_build_object('analyst_notes','missing'))))$$,'PT409',NULL,'Missing second result rolls back first update');
SELECT is((SELECT analyst_notes FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'batch note','Earlier update was rolled back');
SELECT throws_ok($$SELECT public.save_draft_results('f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object(
  'id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),
  'patch',jsonb_build_object('status','approved'))))$$,'22023',NULL,'Batch cannot bypass approval workflow');
SELECT ok(NOT has_function_privilege('anon','public.save_draft_results(uuid,jsonb)','EXECUTE'),'Anonymous batch save forbidden');
SELECT throws_ok($bind$SELECT public.save_draft_results_for_actor('f6000000-0000-4000-8000-000000000002','f6000000-0000-4000-8000-000000000001','f6000000-0000-4000-8000-000000000010','[]'::jsonb)$bind$,'42501',NULL,'Stale draft confirmation actor refused');
SELECT throws_ok($bind$SELECT public.save_draft_results_for_actor('f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000021','f6000000-0000-4000-8000-000000000010','[]'::jsonb)$bind$,'42501',NULL,'Stale draft confirmation laboratory refused');
SELECT is(public.save_draft_results_for_actor('f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object(
 'id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('analyst_notes','batch note')))),1,'Bound draft confirmation saves for intended identity');
SELECT ok(NOT has_function_privilege('anon','public.save_draft_results_for_actor(uuid,uuid,uuid,jsonb)','EXECUTE'),'Anonymous bound draft save forbidden');
SELECT set_config('test.original_entered_at',(SELECT entered_at::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),true);
SELECT is(public.save_draft_results_for_actor('f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('analysis_date',current_date,'batch_id','B-01','instrument_id','I-01')))),1,'Assigned analyst saves optional analysis details');
SELECT ok((SELECT analysis_date=current_date AND batch_id='B-01' AND instrument_id='I-01' AND entered_at::text=current_setting('test.original_entered_at') FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Details persist without rewriting measurement entry time');
SELECT throws_ok($meta$SELECT public.save_draft_results_for_actor('f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000001','f6000000-0000-4000-8000-000000000010',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'patch',jsonb_build_object('analysis_date',current_date-1,'batch_id','invalid'))))$meta$,'23514',NULL,'Date before collection refuses entire metadata patch');
SELECT is((SELECT batch_id FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'B-01','Invalid analysis date did not change batch ID');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Analyst submits saved value');
SELECT throws_ok($$UPDATE public.results SET status='reviewed' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Dual-role analyst cannot review own entry');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is_empty($$UPDATE public.results SET status='approved' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Admin alone cannot bypass review');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($$UPDATE public.results SET status='reviewed',entered_value='900' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Supervisor cannot change value during review');
SELECT throws_ok($batch$SELECT public.transition_review_results('f6000000-0000-4000-8000-000000000010','pending_review','reject',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'reason','test rejection'),jsonb_build_object('id','ffffffff-ffff-4fff-8fff-ffffffffffff','expectedUpdatedAt','2000-01-01T00:00:00Z','reason','missing')))$batch$,'PT409',NULL,'Review batch rolls back when another row is missing');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'pending_review','Rejected row unchanged after rollback');
SELECT throws_ok($batch$SELECT public.transition_review_results('f6000000-0000-4000-8000-000000000010','pending_review','approve',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt','2000-01-01T00:00:00Z')))$batch$,'PT409',NULL,'Stale review version refused');
SELECT ok(NOT has_function_privilege('anon','public.transition_review_results(uuid,public.result_status,text,jsonb)','EXECUTE'),'Anonymous review batch forbidden');
SELECT throws_ok($batch$SELECT public.transition_review_results('f6000000-0000-4000-8000-000000000010','pending_review','approve',jsonb_build_array(
 jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015')),
 jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'))))$batch$,'22023',NULL,'Set-based review refuses duplicate selection');
SELECT set_config('lablogic.test_current_review_revision',(SELECT updated_at::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),true);
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000006","role":"authenticated"}';
SELECT throws_ok($batch$SELECT public.transition_review_results('f6000000-0000-4000-8000-000000000010','pending_review','approve',jsonb_build_array(jsonb_build_object('id','f6000000-0000-4000-8000-000000000015','expectedUpdatedAt',current_setting('lablogic.test_current_review_revision'))))$batch$,'PT409',NULL,'Unassigned supervisor cannot transition result even with exact current revision');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'pending_review','Rejected batch attempts leave row pending');

SELECT isnt_empty($$UPDATE public.results SET status='reviewed',reviewed_by='f6000000-0000-4000-8000-000000000005' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Assigned supervisor reviews');
SELECT is((SELECT reviewed_by FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'f6000000-0000-4000-8000-000000000004'::uuid,'Database stamps actual reviewer');
SELECT throws_ok($$UPDATE public.results SET status='approved' WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Dual-role reviewer cannot approve same result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved',approved_by='f6000000-0000-4000-8000-000000000002' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Independent QA approves');
SELECT is((SELECT approved_by FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'f6000000-0000-4000-8000-000000000005'::uuid,'Database stamps actual approver');
SELECT is((SELECT entered_value FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'), '1.2','Approved value preserved');
-- REV-13: each authorized read role is barred from ordinary approved writes.
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT is_empty($q$UPDATE public.results SET entered_value='999',canonical_value=999 WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$q$,'Analyst cannot edit own approved result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT is_empty($q$UPDATE public.results SET entered_value='999',canonical_value=999 WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$q$,'Supervisor cannot edit approved result');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is_empty($q$UPDATE public.results SET entered_value='999',canonical_value=999 WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$q$,'QA cannot edit approved result outside controlled correction');
SELECT is((SELECT entered_value FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'1.2','Unauthorized role writes preserve approved value');
-- #41: use the actual independently approved result and its derived sample
-- status, not manually inserted audit records, to check QA read access.
SELECT is((SELECT count(*) FROM public.read_audit_page(auth.uid(),public.get_my_org_id(),'results','f6000000-0000-4000-8000-000000000015') WHERE action='update' AND user_id='f6000000-0000-4000-8000-000000000003'::uuid AND previous_text::jsonb->>'entered_value' IS NULL AND new_text::jsonb->>'entered_value'='1.2' AND created_at IS NOT NULL),1::bigint,'QA can inspect actual analyst result-entry event and prior value');
SELECT is((SELECT count(*) FROM public.read_audit_page(auth.uid(),public.get_my_org_id(),'samples','f6000000-0000-4000-8000-000000000011') WHERE action='update' AND user_id=auth.uid() AND previous_text::jsonb->>'status'='in_progress' AND new_text::jsonb->>'status'='completed' AND created_at IS NOT NULL),1::bigint,'QA can inspect automatic sample completion event and actual actor');
-- #40: approval-time metadata and actual actor, captured atomically.
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),1::bigint,'One approval snapshot created');
SELECT is((SELECT approved_by FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),'f6000000-0000-4000-8000-000000000005'::uuid,'Snapshot uses actual QA actor');
SELECT is((SELECT approver_name FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),'Synthetic QA Approver','Snapshot stores actual approver name');
SELECT is((SELECT approved_at FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),(SELECT approved_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Snapshot approval timestamp matches result');
SELECT is((SELECT metadata->>'method_code' FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),'WF-M','Method code retained');
SELECT is((SELECT (metadata->>'significant_figures')::integer FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),3,'Configured significant figures retained in authenticated approval snapshot');
SELECT is((SELECT (metadata->>'mdl')::numeric FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),0.1::numeric,'Approval MDL retained');
SELECT is((SELECT analytical_value->>'entered_value' FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),'1.2','Approved analytical value retained');
SELECT ok((SELECT analytical_value->>'analysis_date'=current_date::text AND analytical_value->>'batch_id'='B-01' AND analytical_value->>'instrument_id'='I-01' FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),'Approval snapshot retains recorded analysis details');
SELECT throws_ok($$UPDATE public.result_approval_snapshots SET approver_name='Forged' WHERE result_id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'QA cannot rewrite snapshot');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is_empty($$UPDATE public.results SET entered_value='999' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Admin cannot edit approved result');
SELECT throws_ok($$DELETE FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'$$,'42501',NULL,'Admin cannot delete approved result');
-- Check actual recipient rows under the isolated test database owner.
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.methods SET code='WF-M-NEW' WHERE id='f6000000-0000-4000-8000-000000000012';
UPDATE public.parameters SET name='Renamed workflow parameter' WHERE id='f6000000-0000-4000-8000-000000000013';
UPDATE public.profiles SET full_name='Renamed QA' WHERE id='f6000000-0000-4000-8000-000000000005';
SELECT is((SELECT metadata->>'method_code' FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),'WF-M','Later method rename does not change approval snapshot');
SELECT is((SELECT metadata->>'parameter_name' FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),'Workflow parameter','Later parameter rename does not change approval snapshot');
SELECT is((SELECT approver_name FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),'Synthetic QA Approver','Later profile rename does not change approval snapshot');
SELECT ok(NOT has_table_privilege('anon','public.result_approval_snapshots','SELECT'),'Anonymous snapshot read forbidden');
SELECT ok(NOT has_table_privilege('authenticated','public.result_approval_snapshots','INSERT'),'Clients cannot create approval snapshots');
SELECT ok(NOT has_table_privilege('authenticated','public.result_approval_snapshots','DELETE'),'Clients cannot delete approval snapshots');
SELECT ok(NOT has_table_privilege('service_role','public.result_approval_snapshots','UPDATE'),'Service API cannot rewrite snapshot');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000015' AND title='Result awaiting review' AND user_id='f6000000-0000-4000-8000-000000000004' AND link='/review'),1::bigint,'Assigned supervisor notified');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000015' AND title='Result awaiting review' AND user_id IN ('f6000000-0000-4000-8000-000000000003','f6000000-0000-4000-8000-000000000006')),0::bigint,'Own reviewer and unrelated department excluded');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000015' AND title='Result awaiting QA approval' AND user_id='f6000000-0000-4000-8000-000000000005'),1::bigint,'Independent QA notified');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000015' AND title='Result awaiting QA approval' AND user_id='f6000000-0000-4000-8000-000000000004'),0::bigint,'Reviewer cannot approve own review');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000015' AND title='Result Approved' AND user_id='f6000000-0000-4000-8000-000000000003' AND link='/results'),1::bigint,'Analyst receives accessible results link');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000015' AND title='Result Approved' AND user_id='f6000000-0000-4000-8000-000000000002' AND link='/reports'),1::bigint,'Lab administrator receives report link');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000015' AND (organization_id IS DISTINCT FROM 'f6000000-0000-4000-8000-000000000001'::uuid OR user_id='f6000000-0000-4000-8000-000000000022')),0::bigint,'No cross-lab workflow notifications');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),0::bigint,'Other laboratory admin cannot read approval snapshot');
SELECT throws_ok($$INSERT INTO public.validation_errors(result_id,organization_id,error_code,message,severity) VALUES ('f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000021','TEST','Synthetic warning','warning')$$,'42501',NULL,'Cannot attach validation to foreign result');
RESET ROLE;
SET LOCAL "request.jwt.claims" TO '{}';
INSERT INTO public.validation_errors(id,result_id,organization_id,error_code,message,severity) VALUES ('f6000000-0000-4000-8000-000000000023','f6000000-0000-4000-8000-000000000015','f6000000-0000-4000-8000-000000000001','TEST','Synthetic warning','warning');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000023' AND user_id='f6000000-0000-4000-8000-000000000003' AND link='/results'),1::bigint,'Analyst validation notification has permitted route');
SELECT is((SELECT count(*) FROM public.notifications WHERE entity_id='f6000000-0000-4000-8000-000000000023' AND user_id='f6000000-0000-4000-8000-000000000005' AND link='/validations'),1::bigint,'QA validation notification has permitted route');

-- #37: corrected result goes through the full review cycle again.
SELECT ok(NOT has_function_privilege('anon','public.reopen_approved_result(uuid,uuid,timestamptz,timestamptz,text)','EXECUTE'),'Anonymous correction forbidden');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.reopen_approved_result('f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),(SELECT approved_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Incorrect transcription')$$,'42501',NULL,'Admin alone cannot reopen approval');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT is_empty($$UPDATE public.results SET status='draft',revision_reason='bypass' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'QA cannot directly reopen approval');
SELECT throws_ok($$SELECT public.reopen_approved_result('f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),(SELECT approved_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'   ')$$,'22023',NULL,'Blank reason refused');
SELECT throws_ok($$SELECT public.reopen_approved_result('f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015','2000-01-01T00:00:00Z','2000-01-01T00:00:00Z','Stale correction')$$,'PT409',NULL,'Stale approval refused');
SELECT lives_ok($$SELECT public.reopen_approved_result('f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),(SELECT approved_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Incorrect transcription')$$,'QA returns approved measurement to original analyst');
SELECT is((SELECT status::text FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'draft','Approval is now a draft');
SELECT is((SELECT revision_number FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),1,'Revision number incremented');
SELECT is((SELECT previous_value FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'1.2','Previous value preserved');
SELECT is((SELECT revision_reason FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Incorrect transcription','Correction reason persisted');
SELECT ok((SELECT approved_by IS NULL AND approved_at IS NULL AND reviewed_by IS NULL AND reviewed_at IS NULL FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Current authorization cleared');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),1::bigint,'Prior approval snapshot retained');
SELECT throws_ok($$SELECT public.reopen_approved_result('f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',now(),now(),'Repeat')$$,'PT409',NULL,'Draft cannot be reopened twice');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET entered_value='1.5',canonical_value=1.5,draft_edit_reason='Synthetic corrected transcription',draft_edit_number=draft_edit_number+1 WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Original analyst corrects measurement');
SELECT isnt_empty($$UPDATE public.results SET status='pending_review',submission_warning_explanation=jsonb_build_object('reason','Synthetic flag checked before resubmission','sourceRevision',updated_at,'flagIds',jsonb_build_array('f6000000-0000-4000-8000-000000000023'),'advisories','[]'::jsonb) WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Analyst resubmits correction');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='reviewed' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Independent supervisor reviews revision');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT isnt_empty($$UPDATE public.results SET status='approved' WHERE id='f6000000-0000-4000-8000-000000000015' RETURNING id$$,'Independent QA approves revision');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015'),2::bigint,'Both approval events preserved');
SELECT is((SELECT analytical_value->>'entered_value' FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015' ORDER BY approved_at LIMIT 1),'1.2','Original approval value unchanged');
SELECT is((SELECT analytical_value->>'entered_value' FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015' ORDER BY approved_at DESC LIMIT 1),'1.5','Corrected approval value preserved');
SELECT is((SELECT count(*) FROM public.result_approval_snapshots WHERE result_id='f6000000-0000-4000-8000-000000000015' AND metadata->>'significant_figures'='3'),2::bigint,'Both approval revisions retain the configured reporting precision');
SELECT ok(EXISTS(SELECT 1 FROM public.audit_logs WHERE entity_id='f6000000-0000-4000-8000-000000000015' AND entity_type='results' AND user_id='f6000000-0000-4000-8000-000000000005' AND new_value->>'revision_reason'='Incorrect transcription' AND previous_value->>'status'='approved' AND new_value->>'status'='draft'),'Correction audit records actual actor and reason');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000022","role":"authenticated"}';
SELECT throws_ok($$SELECT public.reopen_approved_result('f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',now(),now(),'Other lab')$$,'42501',NULL,'External laboratory cannot reopen approval');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($$SELECT public.release_project('f6000000-0000-4000-8000-000000000010','Synthetic release after correction')$$,'Corrected result can be released after re-approval');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT throws_ok($$SELECT public.reopen_approved_result('f6000000-0000-4000-8000-000000000010','f6000000-0000-4000-8000-000000000015',(SELECT updated_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),(SELECT approved_at FROM public.results WHERE id='f6000000-0000-4000-8000-000000000015'),'Post-release correction')$$,'42501',NULL,'Released project cannot be reopened');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000005","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (false,false)$q$,'Released project context refused');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Released project context refused');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Released project context refused');
RESET ROLE;
-- Even a retained stale grant must not authorize an inactive profile.
SET LOCAL "request.jwt.claims" TO '{}';
UPDATE public.profiles SET deactivated_at=now(),deactivated_by='f6000000-0000-4000-8000-000000000002' WHERE id='f6000000-0000-4000-8000-000000000003';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6000000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT results_eq($q$SELECT open_project,reserved_method FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014')$q$,$q$VALUES (false,false)$q$,'Suspended profile returns no workflow context');
SELECT results_eq($q$SELECT lab_id,open_project,reserved_method,supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',true)$q$,$q$SELECT public.get_my_org_id(),c.open_project,c.reserved_method,c.open_project AND public.result_department_role('f6000000-0000-4000-8000-000000000014',true) FROM public.result_workflow_context('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014') c$q$,'Bound parity: Suspended profile returns no workflow context');
SELECT is((SELECT supervisor_allowed FROM public.result_workflow_context_bound('f6000000-0000-4000-8000-000000000011','f6000000-0000-4000-8000-000000000014',false)),false,'Bound optional supervisor check: Suspended profile returns no workflow context');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',false),false,'Suspended analyst cannot use retained department grant');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),false,'Suspended supervisor cannot use retained department grant');
SELECT is(public.result_department_role('f6000000-0000-4000-8000-000000000014',true),public.test_invoker_department_role('f6000000-0000-4000-8000-000000000014',true),'Suspended actor invoker parity');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
