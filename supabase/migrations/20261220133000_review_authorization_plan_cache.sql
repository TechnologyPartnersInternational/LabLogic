-- #35 / PR #134: exact-head mandatory browser review failed with SQLSTATE
-- 57014 (8.082 s); zero approvals committed. The rollback-only profile
-- measured 16,030 get_my_org_id calls (1,050 ms) and 8,000 department checks
-- (490 ms) in the supervisor transition. Use PL/pgSQL's reusable expression
-- plans for the same read-only predicates, not a cache of identity or decisions.
-- The SQL predicates are copied unchanged from the current definitions. Retain
-- STABLE, SECURITY DEFINER, empty search_path and existing ACLs/ownership.
-- No timeout changes, RLS bypass, session flag, or change to approval evidence.
-- Performance benefit remains subject to the existing full browser gate.
CREATE OR REPLACE FUNCTION public.get_my_org_id()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
BEGIN
 RETURN (SELECT p.organization_id FROM public.profiles p WHERE p.id=auth.uid() AND p.deactivated_at IS NULL);
END;
$$;

CREATE OR REPLACE FUNCTION public.result_department_role(_config uuid, _supervisor boolean)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $role$
BEGIN
 RETURN EXISTS (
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
 );
END;
$role$;
