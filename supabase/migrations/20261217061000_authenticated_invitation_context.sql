-- #12: one invitation context and atomic authenticated acceptance.
CREATE OR REPLACE FUNCTION public.get_invitation_context(_token text, _slug text DEFAULT NULL)
RETURNS TABLE(id uuid, email text, roles jsonb, expires_at timestamptz,
  organization_id uuid, name text, slug text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT i.id, i.email, i.roles, i.expires_at, i.organization_id, o.name, o.slug
  FROM public.pending_invitations i
  JOIN public.organizations o ON o.id = i.organization_id
  WHERE i.token = _token AND i.expires_at > now() AND i.accepted_at IS NULL
    AND (_slug IS NULL OR o.slug = _slug)
$$;
REVOKE ALL ON FUNCTION public.get_invitation_context(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_invitation_context(text,text) TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.accept_invitation(_token text, _user_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  invitation_record RECORD;
  role_item JSONB;
  caller_email text;
  current_lab uuid;
  target_department uuid;
BEGIN
  IF auth.uid() IS NULL OR _user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You can only accept an invitation for your own account' USING ERRCODE = '42501';
  END IF;

  -- Same profile lock as register_organization, also serializing two invitations.
  SELECT p.organization_id INTO current_lab FROM public.profiles p
  WHERE p.id = _user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Account profile is not ready' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO invitation_record FROM public.pending_invitations
  WHERE token = _token AND expires_at > now() AND accepted_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;

  SELECT email INTO caller_email FROM auth.users WHERE id = auth.uid();
  IF caller_email IS NULL OR lower(trim(caller_email)) <> lower(trim(invitation_record.email)) THEN
    RAISE EXCEPTION 'This invitation was sent to a different email address' USING ERRCODE = '42501';
  END IF;

  IF invitation_record.organization_id IS NULL OR
     (current_lab IS NOT NULL AND current_lab <> invitation_record.organization_id) OR
     EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = _user_id
             AND ur.organization_id IS NOT NULL AND ur.organization_id <> invitation_record.organization_id)
  THEN
    RAISE EXCEPTION 'Account belongs to another laboratory or invitation has no laboratory' USING ERRCODE = '42501';
  END IF;
  IF jsonb_typeof(invitation_record.roles) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invitation contains no valid roles' USING ERRCODE = '42501';
  END IF;
  IF jsonb_array_length(invitation_record.roles) = 0 THEN
    RAISE EXCEPTION 'Invitation contains no valid roles' USING ERRCODE = '42501';
  END IF;
  UPDATE public.pending_invitations SET accepted_at = now() WHERE id = invitation_record.id;

  IF invitation_record.organization_id IS NOT NULL THEN
    UPDATE public.profiles SET organization_id = invitation_record.organization_id WHERE id = _user_id;
  END IF;

  FOR role_item IN SELECT * FROM jsonb_array_elements(invitation_record.roles)
  LOOP
    target_department := (role_item->>'department_id')::uuid;
    IF target_department IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.departments d WHERE d.id = target_department
      AND d.organization_id = invitation_record.organization_id
    ) THEN
      RAISE EXCEPTION 'Invitation department is not in this laboratory' USING ERRCODE = '42501';
    END IF;
    INSERT INTO public.user_roles (user_id, role, lab_section, department_id, organization_id, assigned_by)
    VALUES (
      _user_id, (role_item->>'role')::lab_role,
      CASE WHEN role_item->>'lab_section' IS NOT NULL THEN (role_item->>'lab_section')::lab_section ELSE NULL END,
      CASE WHEN role_item->>'department_id' IS NOT NULL THEN (role_item->>'department_id')::uuid ELSE NULL END,
      invitation_record.organization_id, invitation_record.invited_by
    ) ON CONFLICT DO NOTHING;
  END LOOP;
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION public.accept_invitation(text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_invitation(text,uuid) TO authenticated, service_role;
