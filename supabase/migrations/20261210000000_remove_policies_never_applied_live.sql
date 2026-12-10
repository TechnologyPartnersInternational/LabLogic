-- 20260226231541 was never applied to the live database, so these policies only exist on fresh databases.
DROP POLICY IF EXISTS "Users can view clients" ON public.clients;
DROP POLICY IF EXISTS "Users can view all projects" ON public.projects;
DROP POLICY IF EXISTS "Users can view all samples" ON public.samples;
