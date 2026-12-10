INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types) VALUES
  ('avatars', 'avatars', true, 2097152, ARRAY['image/jpeg', 'image/png', 'image/webp']),
  ('org-logos', 'org-logos', true, 2097152, ARRAY['image/jpeg', 'image/png', 'image/webp']),
  ('compliance-documents', 'compliance-documents', false, 10485760, ARRAY['application/pdf', 'image/jpeg', 'image/png'])
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Avatars are publicly accessible" ON storage.objects;
DROP POLICY IF EXISTS "Users can upload their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "Users can update their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "Users can delete their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "Org logos are publicly accessible" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can upload org logos" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can update org logos" ON storage.objects;

DROP POLICY IF EXISTS "Avatar owners can read their folder" ON storage.objects;
DROP POLICY IF EXISTS "Avatar owners can upload to their folder" ON storage.objects;
DROP POLICY IF EXISTS "Avatar owners can update their folder" ON storage.objects;
DROP POLICY IF EXISTS "Avatar owners can delete from their folder" ON storage.objects;
DROP POLICY IF EXISTS "Lab members can read their lab logo folder" ON storage.objects;
DROP POLICY IF EXISTS "Lab admins can upload their lab logo" ON storage.objects;
DROP POLICY IF EXISTS "Lab admins can update their lab logo" ON storage.objects;
DROP POLICY IF EXISTS "Lab admins can delete their lab logo" ON storage.objects;
DROP POLICY IF EXISTS "Lab members can read their compliance documents" ON storage.objects;
DROP POLICY IF EXISTS "Lab admins can upload compliance documents" ON storage.objects;
DROP POLICY IF EXISTS "Lab admins can update compliance documents" ON storage.objects;
DROP POLICY IF EXISTS "Lab admins can delete compliance documents" ON storage.objects;

-- Public buckets serve /object/public/ URLs without these policies; they only govern API reads and writes.
CREATE POLICY "Avatar owners can read their folder" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "Avatar owners can upload to their folder" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "Avatar owners can update their folder" ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text)
  WITH CHECK (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "Avatar owners can delete from their folder" ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "Lab members can read their lab logo folder" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'org-logos'
    AND (storage.foldername(name))[1] IN (SELECT p.organization_id::text FROM public.profiles p WHERE p.id = auth.uid())
  );

CREATE POLICY "Lab admins can upload their lab logo" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'org-logos'
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid() AND ur.role = 'admin'
        AND ur.organization_id::text = (storage.foldername(name))[1]
    )
  );

CREATE POLICY "Lab admins can update their lab logo" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'org-logos'
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid() AND ur.role = 'admin'
        AND ur.organization_id::text = (storage.foldername(name))[1]
    )
  )
  WITH CHECK (
    bucket_id = 'org-logos'
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid() AND ur.role = 'admin'
        AND ur.organization_id::text = (storage.foldername(name))[1]
    )
  );

CREATE POLICY "Lab admins can delete their lab logo" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'org-logos'
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid() AND ur.role = 'admin'
        AND ur.organization_id::text = (storage.foldername(name))[1]
    )
  );

CREATE POLICY "Lab members can read their compliance documents" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'compliance-documents'
    AND (storage.foldername(name))[1] IN (SELECT p.organization_id::text FROM public.profiles p WHERE p.id = auth.uid())
  );

CREATE POLICY "Lab admins can upload compliance documents" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'compliance-documents'
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid() AND ur.role = 'admin'
        AND ur.organization_id::text = (storage.foldername(name))[1]
    )
  );

CREATE POLICY "Lab admins can update compliance documents" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'compliance-documents'
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid() AND ur.role = 'admin'
        AND ur.organization_id::text = (storage.foldername(name))[1]
    )
  )
  WITH CHECK (
    bucket_id = 'compliance-documents'
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid() AND ur.role = 'admin'
        AND ur.organization_id::text = (storage.foldername(name))[1]
    )
  );

CREATE POLICY "Lab admins can delete compliance documents" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'compliance-documents'
    AND EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = auth.uid() AND ur.role = 'admin'
        AND ur.organization_id::text = (storage.foldername(name))[1]
    )
  );
