-- #12: display actual invited department rather than the legacy role enum.
-- A token reveals only the departments of its own invitation's laboratory.
CREATE OR REPLACE FUNCTION public.get_invitation_context(_token text, _slug text DEFAULT NULL)
RETURNS TABLE(id uuid, email text, roles jsonb, expires_at timestamptz,
  organization_id uuid, name text, slug text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT i.id, i.email,
    CASE WHEN jsonb_typeof(i.roles) = 'array' THEN (
      SELECT coalesce(jsonb_agg(
        CASE WHEN jsonb_typeof(r.item) = 'object' THEN
          (r.item - 'department_name') ||
          CASE WHEN d.id IS NOT NULL THEN jsonb_build_object('department_name', d.name)
               ELSE '{}'::jsonb END
        ELSE r.item END ORDER BY r.ord), '[]'::jsonb)
      FROM jsonb_array_elements(i.roles) WITH ORDINALITY AS r(item, ord)
      LEFT JOIN public.departments d ON d.id::text = lower(r.item->>'department_id')
        AND d.organization_id = i.organization_id
    ) ELSE i.roles END,
    i.expires_at, i.organization_id, o.name, o.slug
  FROM public.pending_invitations i
  JOIN public.organizations o ON o.id = i.organization_id
  WHERE i.token = _token AND i.expires_at > now() AND i.accepted_at IS NULL
    AND (_slug IS NULL OR o.slug = _slug)
$$;
REVOKE ALL ON FUNCTION public.get_invitation_context(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_invitation_context(text,text) TO anon, authenticated, service_role;
