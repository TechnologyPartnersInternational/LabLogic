-- Bind QC browser confirmation and comparison to the actual pair revision.
-- Existing authorization and calculation rules remain unchanged.
CREATE FUNCTION public.set_qc_parent_sample_at_revision(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,
 _expected_paired_at timestamptz,_parent_id uuid,_reason text
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $pair$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); project uuid; current_pair public.samples%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'QC pairing requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory registration role required' USING ERRCODE='42501';
 END IF;
 SELECT s.project_id INTO project FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample unavailable' USING ERRCODE='42501'; END IF;
 -- Same parent-project lock order as the established pair operation.
 PERFORM 1 FROM public.projects p WHERE p.id=project AND p.organization_id=lab
   AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Active unreleased laboratory project required' USING ERRCODE='42501'; END IF;
 SELECT s.* INTO current_pair FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab AND s.project_id=project;
 IF NOT FOUND OR current_pair.qc_parent_sample_id IS DISTINCT FROM _expected_parent
   OR current_pair.qc_paired_at IS DISTINCT FROM _expected_paired_at THEN
   RAISE EXCEPTION 'QC relationship revision changed; refresh and retry' USING ERRCODE='40001';
 END IF;
 PERFORM public.set_qc_parent_sample(_expected_actor,_expected_lab,_sample_id,_expected_parent,_parent_id,_reason);
END;
$pair$;
REVOKE ALL ON FUNCTION public.set_qc_parent_sample_at_revision(uuid,uuid,uuid,uuid,timestamptz,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.set_qc_parent_sample_at_revision(uuid,uuid,uuid,uuid,timestamptz,uuid,text) TO authenticated;

CREATE FUNCTION public.get_duplicate_qc_comparison_at_pair(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_expected_paired_at timestamptz
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,
 native_value numeric,duplicate_value numeric,rpd_percent numeric,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $compare$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 -- Stable invoker functions use the same statement snapshot for this check and RPD.
 IF NOT EXISTS (SELECT 1 FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab
   AND s.sample_type='DUP' AND s.qc_parent_sample_id IS NOT DISTINCT FROM _expected_parent
   AND s.qc_paired_at IS NOT DISTINCT FROM _expected_paired_at) THEN
   RAISE EXCEPTION 'QC relationship revision changed; refresh and retry' USING ERRCODE='40001';
 END IF;
 RETURN QUERY SELECT * FROM public.get_duplicate_qc_comparison(_expected_actor,_expected_lab,_sample_id);
END;
$compare$;
REVOKE ALL ON FUNCTION public.get_duplicate_qc_comparison_at_pair(uuid,uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_duplicate_qc_comparison_at_pair(uuid,uuid,uuid,uuid,timestamptz) TO authenticated;
