BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(22);

-- Storage blocks direct SQL deletes by default; lift that for this transaction so delete policies can be tested.
SET LOCAL storage.allow_delete_query = 'true';

INSERT INTO auth.users (id, email) VALUES
  ('a0000000-0000-0000-0000-00000000000a', 'admin@lab-a.test'),
  ('a0000000-0000-0000-0000-00000000000b', 'analyst@lab-a.test'),
  ('b0000000-0000-0000-0000-00000000000a', 'admin@lab-b.test');

INSERT INTO public.organizations (id, name, slug, created_by) VALUES
  ('a1111111-1111-1111-1111-111111111111', 'Lab A', 'storage-test-lab-a', 'a0000000-0000-0000-0000-00000000000a'),
  ('b2222222-2222-2222-2222-222222222222', 'Lab B', 'storage-test-lab-b', 'b0000000-0000-0000-0000-00000000000a');

UPDATE public.profiles SET organization_id = 'a1111111-1111-1111-1111-111111111111'
WHERE id IN ('a0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-00000000000b');
UPDATE public.profiles SET organization_id = 'b2222222-2222-2222-2222-222222222222'
WHERE id = 'b0000000-0000-0000-0000-00000000000a';

INSERT INTO public.user_roles (user_id, role, organization_id) VALUES
  ('a0000000-0000-0000-0000-00000000000a', 'admin', 'a1111111-1111-1111-1111-111111111111'),
  ('b0000000-0000-0000-0000-00000000000a', 'admin', 'b2222222-2222-2222-2222-222222222222');

INSERT INTO storage.objects (bucket_id, name) VALUES
  ('compliance-documents', 'a1111111-1111-1111-1111-111111111111/accreditation.pdf'),
  ('org-logos', 'a1111111-1111-1111-1111-111111111111/logo.png'),
  ('avatars', 'a0000000-0000-0000-0000-00000000000a/avatar.png');

INSERT INTO public.compliance_documents (id,organization_id,document_type,name,issue_date,expiry_date,file_url,created_by) VALUES
 ('a1111111-1111-4111-8111-111111111112','a1111111-1111-1111-1111-111111111111','accreditation','Synthetic accreditation','2026-01-01','2027-01-01','a1111111-1111-1111-1111-111111111111/accreditation.pdf','a0000000-0000-0000-0000-00000000000a');

SELECT is(
  (SELECT public FROM storage.buckets WHERE id = 'compliance-documents'),
  false,
  'compliance-documents bucket is private'
);

SELECT ok(
  (SELECT file_size_limit IS NOT NULL AND allowed_mime_types IS NOT NULL FROM storage.buckets WHERE id = 'compliance-documents')
  AND (SELECT file_size_limit IS NOT NULL AND allowed_mime_types IS NOT NULL FROM storage.buckets WHERE id = 'org-logos')
  AND (SELECT file_size_limit IS NOT NULL AND allowed_mime_types IS NOT NULL FROM storage.buckets WHERE id = 'avatars'),
  'every bucket has a size limit and allowed file types'
);

SET LOCAL ROLE authenticated;

SET LOCAL request.jwt.claims TO '{"sub":"b0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

SELECT is(
  (SELECT count(*) FROM storage.objects WHERE bucket_id = 'compliance-documents'),
  0::bigint,
  'Lab B admin cannot read Lab A compliance documents'
);
SELECT is(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'compliance_documents',NULL,1)::jsonb->>'total_count','0','Lab B archive contains no Lab A compliance rows');

SELECT throws_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('compliance-documents', 'a1111111-1111-1111-1111-111111111111/forged.pdf')$$,
  '42501',
  NULL,
  'Lab B admin cannot upload into Lab A compliance documents'
);

SELECT is_empty(
  $$DELETE FROM storage.objects WHERE bucket_id = 'compliance-documents' RETURNING name$$,
  'Lab B admin cannot delete Lab A compliance documents'
);

SELECT throws_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('org-logos', 'a1111111-1111-1111-1111-111111111111/logo-2.png')$$,
  '42501',
  NULL,
  'Lab B admin cannot upload a logo for Lab A'
);

SELECT is_empty(
  $$UPDATE storage.objects SET metadata = '{"replaced":true}' WHERE bucket_id = 'org-logos' AND name = 'a1111111-1111-1111-1111-111111111111/logo.png' RETURNING name$$,
  'Lab B admin cannot overwrite the Lab A logo'
);

SELECT is_empty(
  $$DELETE FROM storage.objects WHERE bucket_id = 'org-logos' AND name = 'a1111111-1111-1111-1111-111111111111/logo.png' RETURNING name$$,
  'Lab B admin cannot delete the Lab A logo'
);

SELECT throws_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('avatars', 'a0000000-0000-0000-0000-00000000000a/avatar.jpg')$$,
  '42501',
  NULL,
  'a user cannot upload into another user''s profile picture folder'
);

SELECT is_empty(
  $$UPDATE storage.objects SET metadata = '{"replaced":true}' WHERE bucket_id = 'avatars' AND name = 'a0000000-0000-0000-0000-00000000000a/avatar.png' RETURNING name$$,
  'a user cannot overwrite another user''s profile picture'
);

SELECT lives_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('org-logos', 'b2222222-2222-2222-2222-222222222222/logo.png')$$,
  'Lab B admin can upload the Lab B logo'
);

SET LOCAL request.jwt.claims TO '{"sub":"a0000000-0000-0000-0000-00000000000b","role":"authenticated"}';

SELECT is(
  (SELECT count(*) FROM storage.objects WHERE bucket_id = 'compliance-documents'),
  1::bigint,
  'a Lab A member can read Lab A compliance documents'
);
SELECT throws_ok($q$SELECT public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'compliance_documents',NULL,1)$q$,'42501',NULL,'Non-admin cannot export compliance archive');

SELECT throws_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('org-logos', 'a1111111-1111-1111-1111-111111111111/logo-3.png')$$,
  '42501',
  NULL,
  'a Lab A member who is not an admin cannot upload the Lab A logo'
);

SELECT throws_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('compliance-documents', 'a1111111-1111-1111-1111-111111111111/permit.pdf')$$,
  '42501',
  NULL,
  'a Lab A member who is not an admin cannot upload compliance documents'
);

SELECT lives_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('avatars', 'a0000000-0000-0000-0000-00000000000b/avatar.png')$$,
  'a user can upload their own profile picture'
);

SET LOCAL request.jwt.claims TO '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

SELECT lives_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('compliance-documents', 'a1111111-1111-1111-1111-111111111111/permit.pdf')$$,
  'a Lab A admin can upload Lab A compliance documents'
);
SELECT is(public.export_laboratory_archive_page(auth.uid(),public.get_my_org_id(),'compliance_documents',NULL,1)::jsonb->'records'->0->'record'->>'file_url','a1111111-1111-1111-1111-111111111111/accreditation.pdf','Lab A archive retains exact compliance object reference');

SELECT isnt_empty(
  $$UPDATE storage.objects SET metadata = '{"replaced":true}' WHERE bucket_id = 'org-logos' AND name = 'a1111111-1111-1111-1111-111111111111/logo.png' RETURNING name$$,
  'a Lab A admin can overwrite the Lab A logo'
);

RESET ROLE;
SET LOCAL ROLE anon;
SET LOCAL request.jwt.claims TO '{"role":"anon"}';

SELECT is(
  (SELECT count(*) FROM storage.objects WHERE bucket_id = 'compliance-documents'),
  0::bigint,
  'anonymous visitors cannot read compliance documents'
);

SELECT throws_ok(
  $$INSERT INTO storage.objects (bucket_id, name) VALUES ('org-logos', 'a1111111-1111-1111-1111-111111111111/logo-4.png')$$,
  '42501',
  NULL,
  'anonymous visitors cannot upload logos'
);

SELECT * FROM finish();

ROLLBACK;
