BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(15);
INSERT INTO auth.users(id,email) VALUES
 ('fa420000-0000-4000-8000-000000000001','registry-export-a@archive.test'),
 ('fa420000-0000-4000-8000-000000000002','registry-export-b@archive.test'),
 ('fa420000-0000-4000-8000-000000000003','registry-export-supervisor@archive.test');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"fa420000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT lives_ok($$SELECT public.register_organization_with_packs(auth.uid(),'Registry Export A','registry-export-a',ARRAY['petrochemical','food_beverage'])$$,'Register representative multi-pack laboratory');
SELECT is(public.create_lab_matrix(auth.uid(),public.get_my_org_id(),'archive_hydraulic','Hydraulic archive fixture'),'archive_hydraulic','Create a private custom matrix for export');
SELECT is((public.export_laboratory_records()::jsonb->'lab_matrices'),
 (SELECT jsonb_agg(to_jsonb(m) ORDER BY code COLLATE "C") FROM public.lab_matrices m),'Full archive contains every matrix, exactly');
SELECT is((public.export_laboratory_records()::jsonb->'lab_starter_packs'),
 (SELECT jsonb_agg(to_jsonb(p) ORDER BY pack_id COLLATE "C") FROM public.lab_starter_packs p),'Full archive contains every installed pack and installation instant exactly');
SELECT is((SELECT jsonb_agg(r->'record' ORDER BY (r->>'key') COLLATE "C")
 FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_matrices',NULL,200)::jsonb->'records') r),
 public.export_laboratory_records()::jsonb->'lab_matrices','Paged matrix export equals full export');
SELECT is((SELECT jsonb_agg(r->'record' ORDER BY (r->>'key') COLLATE "C")
 FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_starter_packs',NULL,200)::jsonb->'records') r),
 public.export_laboratory_records()::jsonb->'lab_starter_packs','Paged starter-pack export equals full export');
SELECT is(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_starter_packs',NULL,1)::jsonb->>'next_cursor','food_beverage','Pack cursor uses pack ID, not nonexistent UUID id');
SELECT is(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_starter_packs','food_beverage',1)::jsonb->'records'->0->>'key','petrochemical','Second pack page resumes exactly at next pack identity');
SELECT is(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_matrices',NULL,1)::jsonb->>'next_cursor','archive_hydraulic','Matrix cursor uses registered code');
SELECT ok(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_matrices','archive_hydraulic',1)::jsonb->'records'->0->>'key' > 'archive_hydraulic','Next matrix page advances beyond the first code');
SELECT throws_ok($$SELECT public.export_laboratory_archive_page('fa420000-0000-4000-8000-000000000002',public.get_my_org_id(),'lab_matrices',NULL,100)$$,'42501',NULL,'Stale actor cannot export registry');
RESET ROLE;
UPDATE public.profiles SET organization_id=(SELECT id FROM public.organizations WHERE slug='registry-export-a') WHERE id='fa420000-0000-4000-8000-000000000003';
INSERT INTO public.user_roles(user_id,role,organization_id) SELECT id,'lab_supervisor',organization_id FROM public.profiles WHERE id='fa420000-0000-4000-8000-000000000003';
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claims" TO '{"sub":"fa420000-0000-4000-8000-000000000003","role":"authenticated"}';
SELECT throws_ok($$SELECT public.export_laboratory_records()$$,'42501',NULL,'Supervisor cannot export complete laboratory registry');
SELECT throws_ok($$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_starter_packs',NULL,100)$$,'42501',NULL,'Supervisor cannot export paged registry');
SET LOCAL "request.jwt.claims" TO '{"sub":"fa420000-0000-4000-8000-000000000002","role":"authenticated"}';
SELECT lives_ok($$SELECT public.register_organization(auth.uid(),'Registry Export B','registry-export-b')$$,'Register separate environmental laboratory');
SELECT ok(NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.export_laboratory_records()::jsonb->'lab_matrices') r WHERE r->>'code'='archive_hydraulic')
 AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'lab_starter_packs',NULL,200)::jsonb->'records') r WHERE r->>'key'='petrochemical'),'Other laboratory cannot see custom matrix or installed pack');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
