BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(10);
INSERT INTO auth.users(id,email) VALUES ('f5510000-0000-4000-8000-000000000001','init-rule-admin@synthetic.test'),('f5510000-0000-4000-8000-000000000002','init-rule-qa@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES ('f5510000-0000-4000-8000-000000000003','Synthetic rule initialization','synthetic-rule-initialization'),('f5510000-0000-4000-8000-000000000004','Other initialization lab','other-rule-initialization');
UPDATE public.profiles SET organization_id='f5510000-0000-4000-8000-000000000003' WHERE id IN ('f5510000-0000-4000-8000-000000000001','f5510000-0000-4000-8000-000000000002');
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES ('f5510000-0000-4000-8000-000000000001','admin','f5510000-0000-4000-8000-000000000003'),('f5510000-0000-4000-8000-000000000002','qa_officer','f5510000-0000-4000-8000-000000000003');
INSERT INTO public.validation_rule_configs(organization_id,rule_id,rule_name,category,enabled,thresholds)
VALUES ('f5510000-0000-4000-8000-000000000003','cod_bod_ratio','Existing custom setting','oxygen_demand',false,'{"typical_ratio_min":2,"typical_ratio_max":5}');
SELECT ok(NOT has_function_privilege('anon','public.initialize_validation_rules_for_actor(uuid,uuid)','EXECUTE'),'Anonymous denied');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f5510000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT throws_ok($$SELECT public.initialize_validation_rules_for_actor('f5510000-0000-4000-8000-000000000002','f5510000-0000-4000-8000-000000000003')$$,'42501',NULL,'Wrong actor denied');
SELECT throws_ok($$SELECT public.initialize_validation_rules_for_actor('f5510000-0000-4000-8000-000000000001','f5510000-0000-4000-8000-000000000004')$$,'42501',NULL,'Wrong laboratory denied');
SELECT is(public.initialize_validation_rules_for_actor('f5510000-0000-4000-8000-000000000001','f5510000-0000-4000-8000-000000000003'),7,'Only seven missing rules created');
SELECT is(public.initialize_validation_rules_for_actor('f5510000-0000-4000-8000-000000000001','f5510000-0000-4000-8000-000000000003'),0,'Repeat initialization is idempotent');
SELECT is((SELECT count(*) FROM public.validation_rule_configs WHERE organization_id='f5510000-0000-4000-8000-000000000003'),8::bigint,'All eight rule categories present');
SELECT ok((SELECT NOT enabled AND thresholds='{"typical_ratio_min":2,"typical_ratio_max":5}'::jsonb AND rule_name='Existing custom setting' FROM public.validation_rule_configs WHERE rule_id='cod_bod_ratio'),'Existing disabled rule preserved exactly');
SELECT ok((SELECT count(*)=7 AND count(DISTINCT a.entity_id)=7
 FROM public.audit_logs a JOIN public.validation_rule_configs c ON c.id=a.entity_id
 WHERE a.entity_type='validation_rule_configs' AND a.action='create'
 AND a.user_id=auth.uid() AND a.actor_source='authenticated' AND a.created_at IS NOT NULL
 AND a.organization_id='f5510000-0000-4000-8000-000000000003' AND c.organization_id=a.organization_id
 AND c.rule_id<>'cod_bod_ratio' AND a.new_value=to_jsonb(c) AND a.previous_value IS NULL),
 'Each initialized rule retains exactly one accountable creation audit event and exact row snapshot');
SET LOCAL "request.jwt.claims" TO '{"sub":"f5510000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT throws_ok($$SELECT public.initialize_validation_rules_for_actor('f5510000-0000-4000-8000-000000000002','f5510000-0000-4000-8000-000000000003')$$,'42501',NULL,'QA cannot initialize administrator settings');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.validation_rule_configs WHERE organization_id='f5510000-0000-4000-8000-000000000004'),0::bigint,'Other laboratory unchanged');
SELECT * FROM finish();
ROLLBACK;
