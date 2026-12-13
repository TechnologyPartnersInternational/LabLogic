-- LL-06 #22/#24: sample registration and test assignment must be atomic.
-- RLS and the existing result/parent-lock triggers still apply. No role bypass.
CREATE FUNCTION public.register_samples_with_tests(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_samples jsonb,_config_ids uuid[]
) RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $$
DECLARE
 actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
 item jsonb; sample_row public.samples%ROWTYPE; new_id uuid; created_ids uuid[]:=ARRAY[]::uuid[];
 result_count integer; total_results integer:=0; status_now text; selected_matrix_ids jsonb; assigned_ids uuid[]; expected_ids uuid[];
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'Registration requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Laboratory registration role required' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(_samples) IS DISTINCT FROM 'array' OR coalesce(cardinality(_config_ids),0) NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'Samples and test configurations are required' USING ERRCODE='22023';
 END IF;
 IF jsonb_array_length(_samples) NOT BETWEEN 1 AND 500 OR
    (SELECT count(DISTINCT id) FROM unnest(_config_ids) AS u(id))<>cardinality(_config_ids) THEN
   RAISE EXCEPTION 'Invalid registration batch size or duplicate test selection' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab
    AND p.status='active' AND p.results_issued_date IS NULL AND p.released_at IS NULL) THEN
   RAISE EXCEPTION 'Active unreleased laboratory project required' USING ERRCODE='42501';
 END IF;
 IF (SELECT count(*) FROM public.parameter_configs c WHERE c.organization_id=lab AND c.id=ANY(_config_ids)
      AND EXISTS (SELECT 1 FROM jsonb_array_elements(_samples) AS a(v) WHERE a.v->>'matrix'=c.matrix::text))<>cardinality(_config_ids) THEN
   RAISE EXCEPTION 'Unavailable or unrelated test configuration' USING ERRCODE='23514';
 END IF;
 SELECT jsonb_object_agg(matrix_name,ids) INTO selected_matrix_ids FROM (
   SELECT c.matrix::text AS matrix_name,to_jsonb(array_agg(c.id ORDER BY c.id)) AS ids
   FROM public.parameter_configs c WHERE c.organization_id=lab AND c.id=ANY(_config_ids)
   GROUP BY c.matrix
 ) AS chosen;
 FOR item IN SELECT value FROM jsonb_array_elements(_samples) LOOP
   IF jsonb_typeof(item) IS DISTINCT FROM 'object' THEN
     RAISE EXCEPTION 'Invalid sample record' USING ERRCODE='22023';
   END IF;
   SELECT * INTO sample_row FROM jsonb_populate_record(NULL::public.samples,item);
   IF sample_row.project_id IS DISTINCT FROM _project_id OR nullif(btrim(sample_row.sample_id),'') IS NULL
      OR nullif(btrim(sample_row.field_id),'') IS NULL OR sample_row.matrix IS NULL
      OR sample_row.collection_date IS NULL OR coalesce(sample_row.container_count,1)<1 THEN
     RAISE EXCEPTION 'Required sample metadata is missing or inconsistent' USING ERRCODE='23514';
   END IF;
   -- Only intentional depth variants can share one ID within a registration.
   IF EXISTS (SELECT 1 FROM public.samples s WHERE s.id=ANY(created_ids) AND s.sample_id=btrim(sample_row.sample_id)
     AND (s.field_id IS DISTINCT FROM btrim(sample_row.field_id) OR s.matrix IS DISTINCT FROM sample_row.matrix
          OR s.depth IS NULL OR sample_row.depth IS NULL OR s.depth=sample_row.depth)) THEN
      RAISE EXCEPTION 'Duplicate sample ID or depth in registration' USING ERRCODE='23514';
   END IF;
   -- Existing child trigger locks the project before INSERT. All following
   -- checks see committed previous registrants and the transaction rolls back
   -- even if the last sample or placeholder fails.
   INSERT INTO public.samples(project_id,organization_id,sample_id,field_id,matrix,location,depth,collection_date,
     collection_time,sample_type,preservation_type,container_type,sample_condition,container_count,created_by)
   VALUES(_project_id,lab,btrim(sample_row.sample_id),btrim(sample_row.field_id),sample_row.matrix,sample_row.location,
     sample_row.depth,sample_row.collection_date,sample_row.collection_time,coalesce(sample_row.sample_type,'grab'),
     sample_row.preservation_type,sample_row.container_type,sample_row.sample_condition,coalesce(sample_row.container_count,1),actor)
   RETURNING id INTO new_id;
   SELECT status INTO status_now FROM public.projects WHERE id=_project_id AND organization_id=lab;
   IF status_now IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Project is no longer active' USING ERRCODE='40001'; END IF;
   IF EXISTS (SELECT 1 FROM public.samples s WHERE s.project_id=_project_id AND s.organization_id=lab
       AND s.sample_id=btrim(sample_row.sample_id) AND s.id<>new_id AND NOT(s.id=ANY(created_ids))) THEN
     RAISE EXCEPTION 'Sample ID already registered; refresh and retry' USING ERRCODE='40001';
   END IF;
   SELECT array_agg(value::uuid ORDER BY value::uuid) INTO expected_ids
     FROM jsonb_array_elements_text(selected_matrix_ids->(sample_row.matrix::text));
   IF coalesce(cardinality(expected_ids),0)=0 THEN
     RAISE EXCEPTION 'Every sample needs configured tests' USING ERRCODE='23514';
   END IF;
   WITH inserted AS (
     INSERT INTO public.results(sample_id,parameter_config_id,organization_id,entered_by,status)
     SELECT new_id,c.id,lab,actor,'draft' FROM public.parameter_configs c
      WHERE c.organization_id=lab AND c.id=ANY(expected_ids) AND c.matrix=sample_row.matrix
     RETURNING parameter_config_id
   ) SELECT array_agg(parameter_config_id ORDER BY parameter_config_id) INTO assigned_ids FROM inserted;
   IF assigned_ids IS DISTINCT FROM expected_ids THEN
     RAISE EXCEPTION 'Test configuration changed; refresh and retry' USING ERRCODE='40001';
   END IF;
   result_count:=cardinality(assigned_ids);
   total_results:=total_results+result_count;
   IF total_results>10000 THEN
     RAISE EXCEPTION 'Split oversized registration batches' USING ERRCODE='23514';
   END IF;
   created_ids:=array_append(created_ids,new_id);
 END LOOP;
 RETURN cardinality(created_ids);
END;
$$;
REVOKE ALL ON FUNCTION public.register_samples_with_tests(uuid,uuid,uuid,jsonb,uuid[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.register_samples_with_tests(uuid,uuid,uuid,jsonb,uuid[]) TO authenticated;
