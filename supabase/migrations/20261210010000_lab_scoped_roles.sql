CREATE OR REPLACE FUNCTION public.get_my_org_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT organization_id FROM public.profiles WHERE id = auth.uid()
$$;

CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role public.lab_role)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles ur
    JOIN public.profiles p ON p.id = ur.user_id
    WHERE ur.user_id = _user_id
      AND ur.role = _role
      AND ur.organization_id = p.organization_id
  )
$$;

CREATE OR REPLACE FUNCTION public.is_admin(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT public.has_role(_user_id, 'admin')
$$;

UPDATE public.user_roles ur
SET organization_id = p.organization_id
FROM public.profiles p
WHERE p.id = ur.user_id
  AND ur.organization_id IS NULL
  AND p.organization_id IS NOT NULL;

UPDATE public.notifications n
SET organization_id = p.organization_id
FROM public.profiles p
WHERE p.id = n.user_id
  AND n.organization_id IS NULL
  AND p.organization_id IS NOT NULL;

-- The app inserts some of these rows without organization_id; stamp them with the caller's lab.
ALTER TABLE public.audit_logs ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.calculation_rule_configs ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.clients ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.compliance_documents ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.departments ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.lab_settings ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.methods ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.notifications ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.parameter_configs ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.parameters ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.pending_invitations ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.projects ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.results ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.samples ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.test_package_parameters ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.test_packages ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.user_roles ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.validation_errors ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
ALTER TABLE public.validation_rule_configs ALTER COLUMN organization_id SET DEFAULT public.get_my_org_id();
