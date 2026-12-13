-- #9/#29/#35/#37/#47: preserve the identity of the human confirmation.
-- Existing invoker functions, RLS, row revisions and workflow triggers remain authoritative.
CREATE FUNCTION public.transition_review_results_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_stage public.result_status,_action text,_items jsonb
) RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $review$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Review identity changed' USING ERRCODE='42501';
 END IF;
 RETURN public.transition_review_results(_project_id,_stage,_action,_items);
END;
$review$;
REVOKE ALL ON FUNCTION public.transition_review_results_for_actor(uuid,uuid,uuid,public.result_status,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.transition_review_results_for_actor(uuid,uuid,uuid,public.result_status,text,jsonb) TO authenticated;

CREATE FUNCTION public.submit_draft_results_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_department_id uuid,_items jsonb
) RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $submit$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Submission identity changed' USING ERRCODE='42501';
 END IF;
 RETURN public.submit_draft_results(_project_id,_department_id,_items);
END;
$submit$;
REVOKE ALL ON FUNCTION public.submit_draft_results_for_actor(uuid,uuid,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.submit_draft_results_for_actor(uuid,uuid,uuid,uuid,jsonb) TO authenticated;
