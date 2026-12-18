-- #35: profiling the 4,000-result review found 400,035 nested organization
-- checks (21.29 seconds). Evaluate the same tenant/department predicate once
-- in a narrowly scoped, read-only Boolean authorization helper. Keep the
-- actual result UPDATE and workflow triggers under their existing RLS.
CREATE OR REPLACE FUNCTION public.result_department_role(_config uuid, _supervisor boolean)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $role$
 SELECT EXISTS (
   SELECT 1 FROM public.profiles actor
   JOIN public.parameter_configs c ON c.organization_id=actor.organization_id AND c.id=_config
   JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=c.organization_id
   JOIN public.user_roles ur ON ur.organization_id=c.organization_id AND ur.user_id=actor.id
   WHERE actor.id=auth.uid() AND actor.deactivated_at IS NULL
   AND (CASE WHEN _supervisor THEN ur.role='lab_supervisor'
        ELSE ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst') END)
   AND (
     (p.department_id IS NOT NULL AND ur.department_id=p.department_id
       AND EXISTS (SELECT 1 FROM public.departments d WHERE d.id=p.department_id AND d.organization_id=c.organization_id))
     OR (p.department_id IS NULL AND ur.department_id IS NULL
       AND (ur.lab_section=p.lab_section OR (NOT _supervisor AND ur.lab_section IS NULL
         AND ur.role::text=p.lab_section::text || '_analyst')))
   )
 )
$role$;
REVOKE ALL ON FUNCTION public.result_department_role(uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.result_department_role(uuid,boolean) TO authenticated,service_role;

-- Restore the pre-PR request timeout; do not hide the bottleneck by raising it.
ALTER FUNCTION public.approve_confirmed_review_for_actor(uuid,uuid,uuid,public.result_status,jsonb,jsonb) RESET statement_timeout;
