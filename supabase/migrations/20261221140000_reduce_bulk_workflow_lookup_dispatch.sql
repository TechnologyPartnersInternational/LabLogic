-- REV-15: repeated real API 4,000-result QA request hit the unchanged 8s timeout
-- despite all 2,135 pgTAP assertions passing. Profile: workflow guard 1.24s,
-- parent lock 0.58s, matrix guard 0.56s. Remove redundant per-row SQL dispatch
-- without changing any actor, status, lock, RLS, evidence or timeout checks.
-- CREATE OR REPLACE retains the established function ACLs and trigger identities.
CREATE OR REPLACE FUNCTION public.result_workflow_context_bound(_sample uuid,_config uuid,_need_supervisor boolean)
RETURNS TABLE(lab_id uuid,open_project boolean,reserved_method boolean,supervisor_allowed boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $context$
DECLARE
 lab uuid := public.get_my_org_id();
 actor uuid := auth.uid();
 parameter_department public.parameters.department_id%TYPE;
 parameter_section public.parameters.lab_section%TYPE;
 sample_project uuid;
BEGIN
 -- The first join-based implementation passed 1,408 assertions but the
 -- slow-runner profile spent 4.8s in 4,000 context calls. Avoid the generic
 -- multi-table join plan and repeated scanning of the larger sample table.
 -- Each lookup is constrained by its primary key and the active actor's lab.
 lab_id:=lab;
 open_project:=false;
 supervisor_allowed:=false;
 reserved_method:=false;
 IF lab IS NULL THEN RETURN NEXT; RETURN; END IF;
 SELECT s.project_id INTO sample_project FROM public.samples s
 WHERE s.id=_sample AND s.organization_id=lab AND s.status<>'released';
 IF NOT FOUND THEN RETURN NEXT; RETURN; END IF;
 PERFORM 1 FROM public.projects p
 WHERE p.id=sample_project AND p.organization_id=lab AND p.results_issued_date IS NULL;
 IF NOT FOUND THEN RETURN NEXT; RETURN; END IF;
 -- Keep the large sample lookup separate. Resolve the three catalogue reads
 -- in a single indexed query; the optional method retains the former false
 -- result when no same-laboratory method is present.
 SELECT p.department_id,p.lab_section,
   coalesce(upper(btrim(m.code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2'),false)
 INTO parameter_department,parameter_section,reserved_method
 FROM public.parameter_configs c
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
 LEFT JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
 WHERE c.id=_config AND c.organization_id=lab;
 IF NOT FOUND THEN
   reserved_method:=false;
   RETURN NEXT; RETURN;
 END IF;
 open_project:=true;
 IF _need_supervisor IS TRUE THEN
   -- The same department predicate as result_department_role(config,true),
   -- using the already verified active profile, config and parameter.
   SELECT EXISTS (
     SELECT 1 FROM public.user_roles ur
     WHERE ur.organization_id=lab AND ur.user_id=actor AND ur.role='lab_supervisor'
     AND ((parameter_department IS NOT NULL AND ur.department_id=parameter_department
       AND EXISTS (SELECT 1 FROM public.departments d WHERE d.id=parameter_department AND d.organization_id=lab))
       OR (parameter_department IS NULL AND ur.department_id IS NULL AND ur.lab_section=parameter_section))
   ) INTO supervisor_allowed;
 END IF;
 RETURN NEXT;
END;
$context$;

CREATE OR REPLACE FUNCTION public.lock_project_for_child_write()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  parent_id uuid;
  child_org uuid;
  sample_key uuid;
  parent_status text;
  parent_issue_date date;
  parent_released_at timestamptz;
BEGIN
  IF TG_TABLE_NAME='samples' THEN
    IF TG_OP='UPDATE' AND (NEW.project_id IS DISTINCT FROM OLD.project_id
       OR NEW.organization_id IS DISTINCT FROM OLD.organization_id) THEN
      RAISE EXCEPTION 'Sample project and laboratory are immutable' USING ERRCODE='42501';
    END IF;
    IF TG_OP='DELETE' THEN parent_id:=OLD.project_id; child_org:=OLD.organization_id;
    ELSE parent_id:=NEW.project_id; child_org:=NEW.organization_id; END IF;
  ELSE
    IF TG_OP='UPDATE' AND (NEW.sample_id IS DISTINCT FROM OLD.sample_id
       OR NEW.organization_id IS DISTINCT FROM OLD.organization_id) THEN
      RAISE EXCEPTION 'Result sample and laboratory are immutable' USING ERRCODE='42501';
    END IF;
    IF TG_OP='DELETE' THEN sample_key:=OLD.sample_id; child_org:=OLD.organization_id;
    ELSE sample_key:=NEW.sample_id; child_org:=NEW.organization_id; END IF;
   END IF;
  IF auth.uid() IS NOT NULL AND (child_org IS NULL OR child_org IS DISTINCT FROM public.get_my_org_id()) THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  -- In the result path, the immutable sample/project relationship can be
  -- resolved inside the locked parent lookup. No lock is cached or skipped.
  IF TG_TABLE_NAME='samples' THEN
    SELECT p.status,p.results_issued_date,p.released_at
      INTO parent_status,parent_issue_date,parent_released_at
      FROM public.projects p
      WHERE p.id=parent_id AND p.organization_id IS NOT DISTINCT FROM child_org
      FOR NO KEY UPDATE;
  ELSE
    SELECT p.status,p.results_issued_date,p.released_at
      INTO parent_status,parent_issue_date,parent_released_at
      FROM public.projects p
      WHERE p.id=(SELECT s.project_id FROM public.samples s
                  WHERE s.id=sample_key AND s.organization_id IS NOT DISTINCT FROM child_org)
        AND p.organization_id IS NOT DISTINCT FROM child_org
      FOR NO KEY UPDATE OF p;
  END IF;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501';
  END IF;
  IF parent_status='completed' OR parent_issue_date IS NOT NULL OR parent_released_at IS NOT NULL THEN
    RAISE EXCEPTION 'Released project data is locked' USING ERRCODE='42501';
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_result_matrix_context()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE lab uuid:=public.get_my_org_id(); sample_matrix text; config_matrix text;
BEGIN
 IF auth.uid() IS NULL THEN
   -- Offline fixture/migration writes remain available; ordinary result guard
   -- independently refuses unauthenticated service API writes.
   RETURN NEW;
 END IF;
 IF lab IS NULL OR NEW.organization_id IS DISTINCT FROM lab THEN
   RAISE EXCEPTION 'Laboratory result context required' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Result context requires read committed isolation' USING ERRCODE='25001';
 END IF;
 -- Preserve the configuration key-share lock and same-tenant sample
 -- lookup in one statement. Missing sample/config still fails closed.
 SELECT (SELECT s.matrix FROM public.samples s WHERE s.id=NEW.sample_id AND s.organization_id=lab),c.matrix
 INTO sample_matrix,config_matrix FROM public.parameter_configs c
 WHERE c.id=NEW.parameter_config_id AND c.organization_id=lab FOR KEY SHARE OF c;
 IF sample_matrix IS NULL OR config_matrix IS DISTINCT FROM sample_matrix THEN
   RAISE EXCEPTION 'Assigned test matrix must match the physical sample matrix' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
