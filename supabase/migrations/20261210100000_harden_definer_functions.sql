CREATE OR REPLACE FUNCTION public.accept_invitation(_token text, _user_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  invitation_record RECORD;
  role_item JSONB;
  caller_email text;
BEGIN
  IF auth.uid() IS NULL OR _user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You can only accept an invitation for your own account' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO invitation_record FROM public.pending_invitations
  WHERE token = _token AND expires_at > now() AND accepted_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;

  SELECT email INTO caller_email FROM auth.users WHERE id = auth.uid();
  IF caller_email IS NULL OR lower(trim(caller_email)) <> lower(trim(invitation_record.email)) THEN
    RAISE EXCEPTION 'This invitation was sent to a different email address' USING ERRCODE = '42501';
  END IF;

  UPDATE public.pending_invitations SET accepted_at = now() WHERE id = invitation_record.id;

  IF invitation_record.organization_id IS NOT NULL THEN
    UPDATE public.profiles SET organization_id = invitation_record.organization_id WHERE id = _user_id;
  END IF;

  FOR role_item IN SELECT * FROM jsonb_array_elements(invitation_record.roles)
  LOOP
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

CREATE OR REPLACE FUNCTION public.register_organization(
  _user_id uuid, _org_name text, _org_slug text,
  _logo_url text DEFAULT NULL, _industry_suite text DEFAULT NULL, _accreditation text DEFAULT NULL
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE _org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR _user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You can only register a laboratory for your own account' USING ERRCODE = '42501';
  END IF;

  -- Lock the profile so two parallel calls cannot both pass the check below.
  PERFORM 1 FROM public.profiles WHERE id = _user_id FOR UPDATE;

  IF EXISTS (SELECT 1 FROM public.profiles WHERE id = _user_id AND organization_id IS NOT NULL)
     OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND organization_id IS NOT NULL) THEN
    RAISE EXCEPTION 'This account already belongs to a laboratory' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.organizations (name, slug, logo_url, industry_suite, accreditation, created_by)
  VALUES (_org_name, _org_slug, _logo_url, _industry_suite, _accreditation, _user_id)
  RETURNING id INTO _org_id;

  UPDATE public.profiles SET organization_id = _org_id WHERE id = _user_id;
  INSERT INTO public.user_roles (user_id, role, organization_id) VALUES (_user_id, 'admin', _org_id);
  RETURN _org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_result_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  sample_record RECORD;
  analyst_id UUID;
  reviewer_name TEXT;
  approver_name TEXT;
BEGIN
  SELECT s.*, p.code as project_code, p.title as project_title
  INTO sample_record
  FROM samples s
  JOIN projects p ON s.project_id = p.id
  WHERE s.id = NEW.sample_id;

  analyst_id := NEW.entered_by;

  IF OLD.status = 'pending_review' AND NEW.status = 'reviewed' THEN
    SELECT full_name INTO reviewer_name FROM profiles WHERE id = NEW.reviewed_by;
    IF analyst_id IS NOT NULL THEN
      PERFORM create_notification(
        analyst_id,
        'Result Reviewed',
        'Your result for sample ' || sample_record.sample_id || ' has been reviewed by ' || COALESCE(reviewer_name, 'a supervisor'),
        'info',
        NEW.reviewed_by,
        'result',
        NEW.id,
        '/review'
      );
    END IF;
  END IF;

  IF OLD.status = 'reviewed' AND NEW.status = 'approved' THEN
    SELECT full_name INTO approver_name FROM profiles WHERE id = NEW.approved_by;
    IF analyst_id IS NOT NULL THEN
      PERFORM create_notification(
        analyst_id,
        'Result Approved',
        'Your result for sample ' || sample_record.sample_id || ' has been approved by ' || COALESCE(approver_name, 'QA'),
        'success',
        NEW.approved_by,
        'result',
        NEW.id,
        '/completed'
      );
    END IF;

    INSERT INTO notifications (user_id, title, message, type, source_user_id, entity_type, entity_id, link, organization_id)
    SELECT DISTINCT
      ur.user_id,
      'Result Approved',
      'Result for sample ' || sample_record.sample_id || ' in project ' || sample_record.project_code || ' has been approved',
      'success',
      NEW.approved_by,
      'result',
      NEW.id,
      '/completed',
      NEW.organization_id
    FROM user_roles ur
    WHERE ur.role = 'admin'
      AND ur.organization_id = NEW.organization_id
      AND ur.user_id != COALESCE(NEW.approved_by, '00000000-0000-0000-0000-000000000000');
  END IF;

  IF NEW.status = 'rejected' AND OLD.status != 'rejected' THEN
    IF analyst_id IS NOT NULL THEN
      PERFORM create_notification(
        analyst_id,
        'Result Rejected',
        'Your result for sample ' || sample_record.sample_id || ' was rejected. Reason: ' || COALESCE(NEW.rejection_reason, 'No reason provided'),
        'error',
        NEW.rejected_by,
        'result',
        NEW.id,
        '/results'
      );
    END IF;
  END IF;

  RETURN NEW;
END;
$$;
