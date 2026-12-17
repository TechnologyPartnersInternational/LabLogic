BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(12);
INSERT INTO auth.users(id,email) VALUES
 ('b1700000-0000-4000-8000-000000000001','workspace-founder@synthetic.test'),
 ('b1700000-0000-4000-8000-000000000002','workspace-second@synthetic.test');
SELECT ok(NOT has_function_privilege('anon','public.register_laboratory_workspace(uuid,text,text,text[],jsonb)','EXECUTE'),'Anonymous registration RPC unavailable');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"b1700000-0000-4000-8000-000000000001","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.register_laboratory_workspace('b1700000-0000-4000-8000-000000000002','Other Lab','workspace-other',ARRAY['environmental'],'[]')$$,'42501','Register your own laboratory','Cannot register for a different identity');
SELECT throws_ok($$SELECT public.register_laboratory_workspace('b1700000-0000-4000-8000-000000000001','New Lab','workspace-first',ARRAY['environmental'],'[]')$$,'23514','Invalid starter departments','Reject missing departments');
SELECT throws_ok($$SELECT public.register_laboratory_workspace('b1700000-0000-4000-8000-000000000001','New Lab','workspace-first',ARRAY['environmental'],'[{"name":"Wet","slug":"wet-chemistry","icon":"beaker","analyte_groups":[]}]')$$,'23514','Invalid starter analyte groups','Reject missing groups');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.organizations WHERE slug='workspace-first'),0::bigint,'Invalid setup creates no laboratory');
SELECT is((SELECT organization_id FROM public.profiles WHERE id='b1700000-0000-4000-8000-000000000001'),NULL::uuid,'Invalid setup leaves no membership');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"b1700000-0000-4000-8000-000000000001","role":"authenticated"}',true);
SELECT isnt(public.register_laboratory_workspace('b1700000-0000-4000-8000-000000000001','New Lab','workspace-first',ARRAY['environmental'],'[{"name":"Wet Chemistry","slug":"wet-chemistry","icon":"beaker","analyte_groups":[{"key":"physico_chemical","label":"Physico-Chemical"}]},{"name":"Microbiology","slug":"microbiology","icon":"microscope","analyte_groups":[{"key":"counts","label":"Counts"}]}]'),NULL::uuid,'Authenticated founder creates atomic workspace');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.departments d JOIN public.organizations o ON o.id=d.organization_id WHERE o.slug='workspace-first'),2::bigint,'Both selected departments created');
SELECT is((SELECT setting_value FROM public.lab_settings s JOIN public.organizations o ON o.id=s.organization_id WHERE o.slug='workspace-first' AND s.setting_key='lab_type'),'environmental'::text,'Lab type stored');
SELECT is((SELECT count(*) FROM public.user_roles r JOIN public.organizations o ON o.id=r.organization_id WHERE o.slug='workspace-first' AND r.role='admin' AND r.user_id='b1700000-0000-4000-8000-000000000001'),1::bigint,'Founder administrator recorded');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"b1700000-0000-4000-8000-000000000002","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.register_laboratory_workspace('b1700000-0000-4000-8000-000000000002','Duplicate Lab','workspace-first',ARRAY['environmental'],'[{"name":"Wet","slug":"wet-chemistry","icon":"beaker","analyte_groups":[{"key":"a","label":"A"}]}]')$$,'23505',NULL,'Duplicate web name rejected by database');
RESET ROLE;
SELECT is((SELECT organization_id FROM public.profiles WHERE id='b1700000-0000-4000-8000-000000000002'),NULL::uuid,'Collision leaves account able to resume without laboratory membership');
SELECT * FROM finish();
ROLLBACK;
