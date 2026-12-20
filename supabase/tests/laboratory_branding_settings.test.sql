BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT no_plan();
INSERT INTO auth.users(id,email) VALUES
 ('f6100000-0000-4000-8000-000000000002','branding-admin@synthetic.test'),
 ('f6100000-0000-4000-8000-000000000003','branding-qa@synthetic.test'),
 ('f6100000-0000-4000-8000-000000000004','branding-external@synthetic.test');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('f6100000-0000-4000-8000-000000000001','Original synthetic lab','branding-original'),
 ('f6100000-0000-4000-8000-000000000005','External synthetic lab','branding-external');
UPDATE public.profiles SET organization_id='f6100000-0000-4000-8000-000000000001' WHERE id IN
 ('f6100000-0000-4000-8000-000000000002','f6100000-0000-4000-8000-000000000003');
UPDATE public.profiles SET organization_id='f6100000-0000-4000-8000-000000000005' WHERE id='f6100000-0000-4000-8000-000000000004';
INSERT INTO public.user_roles(user_id,role,organization_id) VALUES
 ('f6100000-0000-4000-8000-000000000002','admin','f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000003','qa_officer','f6100000-0000-4000-8000-000000000001'),
 ('f6100000-0000-4000-8000-000000000004','admin','f6100000-0000-4000-8000-000000000005');
INSERT INTO public.lab_settings(organization_id,setting_key,setting_value) VALUES
 ('f6100000-0000-4000-8000-000000000001','matrix_depths','{"water":["Surface","10 m"],"sediment":["0–5 cm"]}'),
 ('f6100000-0000-4000-8000-000000000005','matrix_depths','{"water":["External fixture"]}'),
 ('f6100000-0000-4000-8000-000000000001','synthetic_unrecognized_archive_key','Not exportable');
SELECT ok(NOT has_function_privilege('anon','public.save_lab_setting_for_actor(uuid,uuid,text,text)','EXECUTE'),'Anonymous write unavailable');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_name',' Renamed synthetic lab '),'Renamed synthetic lab','Name is trimmed and confirmed');
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_address','Synthetic address'),'Synthetic address','Missing contact row can be created');
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_address','Updated address'),'Updated address','Existing contact row can be changed');
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_accreditation','Recorded synthetic reference'),'Recorded synthetic reference','Accreditation records agree');
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_accreditation',''),'','Accreditation can be cleared explicitly');
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_manager_name',' Synthetic manager '),'Synthetic manager','Manager designation recorded');
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_qa_contact_name','Synthetic contact'),'Synthetic contact','QA contact recorded');
SELECT ok(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_certificate_logo_rgb',repeat('/wAA',28800))=repeat('/wAA',28800),'Exact bounded raster saved');
SELECT is((SELECT value->>'setting_value' FROM jsonb_array_elements(public.export_laboratory_records()::jsonb->'lab_settings') WHERE value->>'setting_key'='matrix_depths'),'{"water":["Surface","10 m"],"sediment":["0–5 cm"]}','Full archive retains exact own depth configuration');
SELECT is((SELECT value->'record'->>'setting_value' FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_settings',NULL,200)::jsonb->'records') WHERE value->'record'->>'setting_key'='matrix_depths'),'{"water":["Surface","10 m"],"sediment":["0–5 cm"]}','Paged archive retains exact own depth configuration');
SELECT ok(NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.export_laboratory_records()::jsonb->'lab_settings') r WHERE r->>'setting_key'='synthetic_unrecognized_archive_key' OR r->>'organization_id'<>'f6100000-0000-4000-8000-000000000001'),'Full archive still excludes unknown and foreign settings');
SELECT ok(NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_settings',NULL,200)::jsonb->'records') r WHERE r->'record'->>'setting_key'='synthetic_unrecognized_archive_key' OR r->'record'->>'organization_id'<>'f6100000-0000-4000-8000-000000000001'),'Paged archive still excludes unknown and foreign settings');
SELECT ok((SELECT value->>'setting_value' FROM jsonb_array_elements(public.export_laboratory_records()::jsonb->'lab_settings') WHERE value->>'setting_key'='lab_certificate_logo_rgb')=repeat('/wAA',28800),'Full archive includes exact certificate logo');
SELECT ok((SELECT value->'record'->>'setting_value' FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_settings',NULL,200)::jsonb->'records') WHERE value->'record'->>'setting_key'='lab_certificate_logo_rgb')=repeat('/wAA',28800),'Paged archive includes exact certificate logo');
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_certificate_logo_rgb','https://synthetic.test/logo.png')$$,'23514','Invalid laboratory setting','Logo URL refused');
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_certificate_logo_rgb',repeat('/wAA',28801))$$,'23514','Invalid laboratory setting','Oversized raster refused');
SELECT throws_ok($$UPDATE public.lab_settings SET setting_value=repeat('=',115200) WHERE organization_id='f6100000-0000-4000-8000-000000000001' AND setting_key='lab_certificate_logo_rgb'$$,'23514',NULL,'Direct write cannot bypass raster format');
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_certificate_logo_rgb',''),'','Future branding explicitly removable');
SELECT is((SELECT value->>'setting_value' FROM jsonb_array_elements(public.export_laboratory_records()::jsonb->'lab_settings') WHERE value->>'setting_key'='lab_manager_name'),'Synthetic manager','Full archive retains recorded manager');
SELECT is((SELECT value->'record'->>'setting_value' FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_settings',NULL,200)::jsonb->'records') WHERE value->'record'->>'setting_key'='lab_qa_contact_name'),'Synthetic contact','Paged archive retains recorded QA contact');
SELECT is(public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_qa_contact_name',''),'','QA contact can be cleared');
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_name',' ')$$,'23514','Invalid laboratory setting','Blank name refused');
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','invalid_key','x')$$,'23514','Invalid laboratory setting','Unknown key refused');
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor('f6100000-0000-4000-8000-000000000003','f6100000-0000-4000-8000-000000000001','lab_name','Wrong actor')$$,'42501','Current laboratory administrator required','Stale actor refused');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_name','QA overwrite')$$,'42501','Current laboratory administrator required','QA only cannot edit branding');
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_certificate_logo_rgb',repeat('/wAA',28800))$$,'42501','Current laboratory administrator required','QA cannot edit logo');
SET LOCAL "request.jwt.claims" TO '{"sub":"f6100000-0000-4000-8000-000000000004","role":"authenticated"}';
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_address','External overwrite')$$,'42501','Current laboratory administrator required','External administrator cannot edit another laboratory');
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_manager_name','External manager')$$,'42501','Current laboratory administrator required','Cross-laboratory contact overwrite refused');
SELECT throws_ok($$SELECT public.save_lab_setting_for_actor(auth.uid(),'f6100000-0000-4000-8000-000000000001','lab_certificate_logo_rgb',repeat('/wAA',28800))$$,'42501','Current laboratory administrator required','Cross-laboratory logo overwrite refused');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.user_roles WHERE user_id='f6100000-0000-4000-8000-000000000002'),1::bigint,'Informational designations do not grant roles');
SELECT is((SELECT name FROM public.organizations WHERE id='f6100000-0000-4000-8000-000000000001'),'Renamed synthetic lab','Canonical registered name updated');
SELECT is((SELECT setting_value FROM public.lab_settings WHERE organization_id='f6100000-0000-4000-8000-000000000001' AND setting_key='lab_name'),'Renamed synthetic lab','Legacy key agrees with canonical name');
SELECT is((SELECT setting_value FROM public.lab_settings WHERE organization_id='f6100000-0000-4000-8000-000000000001' AND setting_key='lab_address'),'Updated address','Authorized contact write retained');
SELECT is((SELECT accreditation FROM public.organizations WHERE id='f6100000-0000-4000-8000-000000000001'),'','Canonical accreditation explicitly cleared');
SELECT is((SELECT name FROM public.organizations WHERE id='f6100000-0000-4000-8000-000000000005'),'External synthetic lab','Other laboratory unchanged');
SELECT * FROM finish();
ROLLBACK;
