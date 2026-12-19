-- PRJ-02: the release register must not advertise readiness when the authoritative
-- chronological guard would refuse the recorded issue date. No historical data changes.
CREATE OR REPLACE FUNCTION public.get_project_release_readiness_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $readiness$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); project_row public.projects%ROWTYPE; evidence record; chronology_valid boolean;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory reporting role required' USING ERRCODE='42501';
 END IF;
 SELECT p.* INTO project_row FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project access required' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT evidence FROM public.project_release_evidence(_project_id,lab);
 -- The release trigger validates the same sequence, including the actual issue
 -- date. Ignore absent optional dates, but never ignore a recorded reversal.
 SELECT NOT EXISTS (
   SELECT 1 FROM (
     SELECT observed,lag(observed) OVER (ORDER BY ordinal) AS previous
     FROM unnest(ARRAY[project_row.sample_collection_date,project_row.sample_receipt_date,
       project_row.analysis_start_date,project_row.analysis_end_date,
       coalesce(project_row.results_issued_date,(statement_timestamp() AT TIME ZONE 'Africa/Lagos')::date)])
       WITH ORDINALITY AS dates(observed,ordinal)
     WHERE observed IS NOT NULL
   ) ordered_dates WHERE observed<previous
 ) INTO chronology_valid;
 RETURN to_jsonb(evidence)||jsonb_build_object(
   'actor_id',actor,'organization_id',lab,'project_id',_project_id,
   'chronology_valid',chronology_valid,
   'is_ready_for_release',evidence.all_approved AND chronology_valid AND project_row.status='active'
     AND project_row.results_issued_date IS NULL AND project_row.released_at IS NULL);
END;
$readiness$;
REVOKE ALL ON FUNCTION public.get_project_release_readiness_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_project_release_readiness_for_actor(uuid,uuid,uuid) TO authenticated;

