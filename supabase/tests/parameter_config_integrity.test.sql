BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(28);
INSERT INTO public.organizations (id,name,slug) VALUES
('e3000000-0000-4000-8000-000000000001','Synthetic config lab A','synthetic-config-a'),
('e3000000-0000-4000-8000-000000000002','Synthetic config lab B','synthetic-config-b');
INSERT INTO public.parameters (id,name,abbreviation,lab_section,analyte_group,organization_id)
VALUES ('e3100000-0000-4000-8000-000000000001','Synthetic config parameter','SYN','wet_chemistry','Test','e3000000-0000-4000-8000-000000000001');
INSERT INTO public.methods (id,code,name,organization,organization_id) VALUES
('e3100000-0000-4000-8000-000000000002','SYN-03','Synthetic method','Internal','e3000000-0000-4000-8000-000000000001'),
('e3100000-0000-4000-8000-000000000004','SYN-03','Other laboratory method','Internal','e3000000-0000-4000-8000-000000000002');
SELECT lives_ok($$
 INSERT INTO public.parameter_configs (id,parameter_id,method_id,matrix,canonical_unit,mdl,loq,organization_id)
 VALUES ('e3100000-0000-4000-8000-000000000003','e3100000-0000-4000-8000-000000000001','e3100000-0000-4000-8000-000000000002','surface_water','mg/L',0,0.005,'e3000000-0000-4000-8000-000000000001')
$$,'Explicit zero MDL allowed');
SELECT is((SELECT report_below_loq_as FROM public.parameter_configs WHERE id='e3100000-0000-4000-8000-000000000003'),'<LOQ','Legacy/default qualified result convention is conservative');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET report_below_loq_as='qualified_value' WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'A qualified estimate needs an approved method reference');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET report_below_loq_as='qualified_value',loq_reporting_reference='Synthetic SOP',loq=mdl WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'A qualified estimate requires a quantitation interval');
SELECT lives_ok($test$ UPDATE public.parameter_configs SET report_below_loq_as='qualified_value',loq_reporting_reference='Synthetic SOP' WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'Unused config permits documented estimate policy');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET mdl=NULL WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'Qualified policy refuses missing MDL rather than accepting UNKNOWN check result');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET loq=NULL WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'Qualified policy refuses missing LOQ rather than accepting UNKNOWN check result');
SELECT lives_ok($$ UPDATE public.parameter_configs SET mdl=0.001,loq=0.01 WHERE id='e3100000-0000-4000-8000-000000000003' $$,'Unused config editable');
SELECT throws_ok($$ UPDATE public.parameter_configs SET mdl=-1 WHERE id='e3100000-0000-4000-8000-000000000003' $$,'23514',NULL,'Negative MDL refused');
SELECT throws_ok($$ UPDATE public.parameter_configs SET loq=0 WHERE id='e3100000-0000-4000-8000-000000000003' $$,'23514',NULL,'LOQ below MDL refused');
SELECT throws_ok($$ UPDATE public.parameter_configs SET min_value=20,max_value=10 WHERE id='e3100000-0000-4000-8000-000000000003' $$,'23514',NULL,'Reversed range refused');
SELECT throws_ok($$ UPDATE public.parameter_configs SET decimal_places=11 WHERE id='e3100000-0000-4000-8000-000000000003' $$,'23514',NULL,'Invalid precision refused');
SELECT lives_ok($test$ UPDATE public.parameter_configs SET significant_figures=3 WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'Unused config accepts significant figures');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET significant_figures=0 WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'Zero significant figures refused');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET significant_figures=16 WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'Excess significant figures refused');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET canonical_unit=' ' WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'Blank unit refused');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET qc_field_blank_max=1 WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'QC limit requires method reference');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET qc_duplicate_max_rpd=201,qc_limit_reference='SYN SOP' WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514',NULL,'Impossible RPD maximum refused');
SELECT lives_ok($test$ UPDATE public.parameter_configs SET qc_field_blank_max=0.7,qc_duplicate_max_rpd=10,qc_limit_reference='SYN SOP' WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'Unused configuration accepts documented maxima');
SELECT throws_ok($$ UPDATE public.parameter_configs SET method_id='e3100000-0000-4000-8000-000000000004' WHERE id='e3100000-0000-4000-8000-000000000003' $$,'23514',NULL,'Cross-lab method refused');
INSERT INTO public.clients (id,name,organization_id) VALUES ('e3200000-0000-4000-8000-000000000001','Synthetic client','e3000000-0000-4000-8000-000000000001');
INSERT INTO public.projects (id,code,title,client_id,organization_id) VALUES ('e3200000-0000-4000-8000-000000000002','SYN-03','Synthetic project','e3200000-0000-4000-8000-000000000001','e3000000-0000-4000-8000-000000000001');
INSERT INTO public.samples (id,project_id,sample_id,matrix,collection_date,organization_id) VALUES ('e3200000-0000-4000-8000-000000000003','e3200000-0000-4000-8000-000000000002','SYN-03','surface_water',current_date,'e3000000-0000-4000-8000-000000000001');
INSERT INTO public.results (sample_id,parameter_config_id,organization_id) VALUES ('e3200000-0000-4000-8000-000000000003','e3100000-0000-4000-8000-000000000003','e3000000-0000-4000-8000-000000000001');
SELECT throws_ok($$ UPDATE public.parameter_configs SET mdl=0.002 WHERE id='e3100000-0000-4000-8000-000000000003' $$,'23514','Assigned parameter configuration requires a controlled revision','Assigned configuration protected');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET significant_figures=NULL WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514','Assigned parameter configuration requires a controlled revision','Assigned reporting mode protected');
SELECT is((SELECT significant_figures FROM public.parameter_configs WHERE id='e3100000-0000-4000-8000-000000000003'),3,'Original reporting mode retained');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET qc_field_blank_max=0.8 WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514','Assigned parameter configuration requires a controlled revision','Assigned QC limit is immutable');
SELECT throws_ok($test$ UPDATE public.parameter_configs SET report_below_loq_as='<LOQ',loq_reporting_reference=NULL WHERE id='e3100000-0000-4000-8000-000000000003' $test$,'23514','Assigned parameter configuration requires a controlled revision','Assigned LOQ policy cannot be rewritten');
SELECT is((SELECT loq_reporting_reference FROM public.parameter_configs WHERE id='e3100000-0000-4000-8000-000000000003'),'Synthetic SOP','Documented policy retained');
SELECT ok(NOT has_function_privilege('authenticated','public.guard_parameter_config_integrity()','EXECUTE'),'Trigger not callable as RPC');
SELECT throws_ok($$
 INSERT INTO public.parameter_configs (parameter_id,method_id,matrix,canonical_unit,mdl,loq,organization_id)
 VALUES ('e3100000-0000-4000-8000-000000000001','e3100000-0000-4000-8000-000000000002','wastewater','mV',-500,-500,'e3000000-0000-4000-8000-000000000001')
$$,'23514','Negative detection limit requires reviewed legacy remediation','Legacy redox exception cannot be used for an unrelated analyte');
SELECT * FROM finish();
ROLLBACK;
