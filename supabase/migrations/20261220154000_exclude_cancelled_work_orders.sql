-- #29 RES-22: complete department assignment manifest, not a result disclosure.
-- This is a planning document; values, result status, analyst identity, notes,
-- client information and approval data are deliberately excluded.
CREATE OR REPLACE FUNCTION public.department_work_order_for_actor(
  _expected_actor uuid, _expected_lab uuid, _project_id uuid, _department_id uuid
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
  actor uuid:=auth.uid();
  lab uuid:=public.get_my_org_id();
  dept public.departments%ROWTYPE;
  project public.projects%ROWTYPE;
  legacy_section text;
  payload jsonb;
  row_count bigint;
BEGIN
  IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
     OR lab IS DISTINCT FROM _expected_lab THEN
    RAISE EXCEPTION 'Laboratory session changed' USING ERRCODE='42501';
  END IF;
  SELECT * INTO dept FROM public.departments d
    WHERE d.id=_department_id AND d.organization_id=lab AND d.is_active;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Department unavailable' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id=actor
       AND ur.organization_id=lab AND (ur.role='admin' OR
       (ur.department_id=dept.id AND ur.role IN ('wet_chemistry_analyst','instrumentation_analyst','microbiology_analyst','lab_supervisor')))) THEN
    RAISE EXCEPTION 'Department assignment required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO project FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Project unavailable' USING ERRCODE='42501';
  END IF;
  legacy_section:=replace(dept.slug,'-','_');
  -- A bad historical link must not silently disappear in the inner joins.
  -- Report only the existence of a catalogue inconsistency, not its contents.
  IF EXISTS (
    SELECT 1 FROM public.samples s JOIN public.results r ON r.sample_id=s.id
    LEFT JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=lab AND c.matrix=s.matrix
    LEFT JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
    LEFT JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
    WHERE s.project_id=project.id AND s.organization_id=lab AND s.status<>'cancelled' AND
      (r.organization_id IS DISTINCT FROM lab OR c.id IS NULL OR p.id IS NULL OR m.id IS NULL)
  ) THEN
    RAISE EXCEPTION 'Project assignment metadata inconsistent' USING ERRCODE='23514';
  END IF;
  SELECT count(*),coalesce(jsonb_agg(to_jsonb(a) ORDER BY a.lab_id,a.sample_id,a.parameter_name,a.config_id),'[]'::jsonb)
    INTO row_count,payload
  FROM (
    SELECT s.id AS sample_id,s.sample_id AS lab_id,s.field_id,s.matrix::text AS matrix,
      s.collection_date::text AS collection_date,c.id AS config_id,
      p.name AS parameter_name,p.abbreviation,m.code AS method_code,c.canonical_unit AS unit
    FROM public.samples s JOIN public.results r ON r.sample_id=s.id AND r.organization_id=lab
    JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=lab AND c.matrix=s.matrix
    JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
    JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
    WHERE s.project_id=project.id AND s.organization_id=lab AND s.status<>'cancelled'
      AND (p.department_id=dept.id OR (p.department_id IS NULL
        AND legacy_section IN ('wet_chemistry','instrumentation','microbiology') AND p.lab_section::text=legacy_section))
    LIMIT 10001
  ) a;
  IF row_count>10000 THEN
    RAISE EXCEPTION 'Work order exceeds printable assignment limit' USING ERRCODE='54000';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(payload) a WHERE a->>'method_code' IS NULL)
     OR row_count<>(SELECT count(DISTINCT (a->>'sample_id',a->>'config_id')) FROM jsonb_array_elements(payload) a) THEN
    RAISE EXCEPTION 'Work order assignment metadata inconsistent' USING ERRCODE='23514';
  END IF;
  RETURN jsonb_build_object('actor_id',actor,'organization_id',lab,'project_id',project.id,
    'department_id',dept.id,'project_code',project.code,'project_title',project.title,
    'department_name',dept.name,'generated_at',statement_timestamp(),'assignments',payload);
END;
$$;
REVOKE ALL ON FUNCTION public.department_work_order_for_actor(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.department_work_order_for_actor(uuid,uuid,uuid,uuid) TO authenticated;
