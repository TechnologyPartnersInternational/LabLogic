-- #23: explicit, reasoned QC relationships. No inferred pair or backfill.
ALTER TABLE public.samples
 ADD COLUMN qc_parent_sample_id uuid REFERENCES public.samples(id) ON DELETE RESTRICT,
 ADD COLUMN qc_pair_reason text,
 ADD COLUMN qc_paired_by uuid,
 ADD COLUMN qc_paired_at timestamptz,
 ADD CONSTRAINT samples_qc_pair_context CHECK (qc_parent_sample_id IS NULL OR
   (qc_parent_sample_id<>id AND sample_type IN ('DUP','MS'))),
 ADD CONSTRAINT samples_qc_pair_evidence CHECK (
   (qc_parent_sample_id IS NULL AND qc_pair_reason IS NULL AND qc_paired_by IS NULL AND qc_paired_at IS NULL)
   OR (qc_pair_reason IS NOT NULL AND length(btrim(qc_pair_reason)) BETWEEN 1 AND 1000
       AND qc_paired_by IS NOT NULL AND qc_paired_at IS NOT NULL));
CREATE INDEX samples_qc_parent_idx ON public.samples(qc_parent_sample_id) WHERE qc_parent_sample_id IS NOT NULL;

CREATE FUNCTION public.guard_qc_pair_context()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $guard$
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.qc_parent_sample_id IS NOT NULL OR NEW.qc_pair_reason IS NOT NULL
     OR NEW.qc_paired_by IS NOT NULL OR NEW.qc_paired_at IS NOT NULL THEN
     RAISE EXCEPTION 'Use the controlled QC pairing operation' USING ERRCODE='42501';
   END IF;
   RETURN NEW;
 END IF;
 IF ROW(NEW.qc_parent_sample_id,NEW.qc_pair_reason,NEW.qc_paired_by,NEW.qc_paired_at)
    IS DISTINCT FROM ROW(OLD.qc_parent_sample_id,OLD.qc_pair_reason,OLD.qc_paired_by,OLD.qc_paired_at)
    AND (current_user NOT IN ('postgres','supabase_admin')
      OR auth.uid() IS NULL OR NEW.qc_paired_by IS DISTINCT FROM auth.uid()) THEN
   RAISE EXCEPTION 'Use the controlled QC pairing operation' USING ERRCODE='42501';
 END IF;
 -- The existing parent-project lock runs first and serializes these changes.
 IF ROW(NEW.matrix,NEW.sample_type) IS DISTINCT FROM ROW(OLD.matrix,OLD.sample_type)
    AND (OLD.qc_parent_sample_id IS NOT NULL OR NEW.qc_parent_sample_id IS NOT NULL
       OR EXISTS (SELECT 1 FROM public.samples x WHERE x.qc_parent_sample_id=OLD.id)) THEN
   RAISE EXCEPTION 'Remove the QC relationship before changing sample context' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_qc_pair_context() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zz_guard_qc_pair_context BEFORE INSERT OR UPDATE ON public.samples
 FOR EACH ROW EXECUTE FUNCTION public.guard_qc_pair_context();

CREATE FUNCTION public.set_qc_parent_sample(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_parent_id uuid,_reason text
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $pair$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); child public.samples%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'QC pairing requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory registration role required' USING ERRCODE='42501';
 END IF;
 IF nullif(btrim(_reason),'') IS NULL OR length(btrim(_reason))>1000 THEN
   RAISE EXCEPTION 'A QC pairing reason is required' USING ERRCODE='22023';
 END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=child.project_id AND p.organization_id=lab
   AND p.status='active' AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Active unreleased laboratory project required' USING ERRCODE='42501'; END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample unavailable' USING ERRCODE='42501'; END IF;
 IF child.sample_type NOT IN ('DUP','MS') OR child.status='released' THEN
   RAISE EXCEPTION 'Only an unreleased duplicate or matrix spike may be paired' USING ERRCODE='23514';
 END IF;
 IF child.qc_parent_sample_id IS DISTINCT FROM _expected_parent THEN
   RAISE EXCEPTION 'QC relationship changed; refresh and retry' USING ERRCODE='40001';
 END IF;
 IF _parent_id IS NOT DISTINCT FROM _expected_parent THEN
   RAISE EXCEPTION 'Select a different QC parent' USING ERRCODE='22023';
 END IF;
 IF _parent_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.samples s
   WHERE s.id=_parent_id AND s.organization_id=lab AND s.project_id=child.project_id
     AND s.matrix=child.matrix AND s.sample_type IN ('grab','composite') AND s.id<>child.id AND s.status<>'released') THEN
   RAISE EXCEPTION 'Select an ordinary sample from the same laboratory, project and matrix' USING ERRCODE='23514';
 END IF;
 UPDATE public.samples SET qc_parent_sample_id=_parent_id,qc_pair_reason=btrim(_reason),
   qc_paired_by=actor,qc_paired_at=clock_timestamp()
 WHERE id=child.id AND organization_id=lab AND qc_parent_sample_id IS NOT DISTINCT FROM _expected_parent;
 IF NOT FOUND THEN RAISE EXCEPTION 'QC relationship changed; refresh and retry' USING ERRCODE='40001'; END IF;
END;
$pair$;
REVOKE ALL ON FUNCTION public.set_qc_parent_sample(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.set_qc_parent_sample(uuid,uuid,uuid,uuid,uuid,text) TO authenticated;

-- RLS-invoker advisory RPD from current approved snapshots only.
-- A matching recorded analytical batch and identical approval configuration
-- are required. Never infer SOP limits, assert pass/fail or gate release.
CREATE FUNCTION public.get_duplicate_qc_comparison(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,
 native_value numeric,duplicate_value numeric,rpd_percent numeric,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $compare$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); child public.samples%ROWTYPE; native public.samples%ROWTYPE;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab AND s.sample_type='DUP';
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory duplicate unavailable' USING ERRCODE='42501'; END IF;
 SELECT s.* INTO native FROM public.samples s WHERE s.id=child.qc_parent_sample_id AND s.organization_id=lab
    AND s.project_id=child.project_id AND s.matrix=child.matrix AND s.sample_type IN ('grab','composite');
 IF NOT FOUND THEN RAISE EXCEPTION 'An explicit comparable native sample is required' USING ERRCODE='23514'; END IF;
 RETURN QUERY
 WITH readings AS (
   SELECT r.sample_id,r.parameter_config_id,r.batch_id,r.status,r.approved_at,
       a.metadata AS meta,a.analytical_value AS val,
       count(*) OVER (PARTITION BY r.sample_id,r.parameter_config_id) AS n
   FROM public.results r
   LEFT JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.organization_id=lab
     AND a.sample_id=r.sample_id AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.organization_id=lab AND r.sample_id IN (child.id,native.id)
 ), unique_readings AS (
   SELECT r.*,
     CASE WHEN r.status='approved' AND r.approved_at IS NOT NULL
         AND r.val->'is_calculated'='false'::jsonb AND r.val->'is_below_mdl'='false'::jsonb
         AND r.val->'qualifier'='null'::jsonb
         AND jsonb_typeof(r.val->'canonical_value')='number'
         AND jsonb_typeof(r.meta->'mdl')='number' AND jsonb_typeof(r.meta->'loq')='number'
         AND nullif(btrim(r.val->>'canonical_unit'),'') IS NOT NULL
         AND r.val->>'canonical_unit'=r.meta->>'canonical_unit'
         AND r.meta->>'matrix'=child.matrix::text
         AND r.meta->>'parameter_config_id'=r.parameter_config_id::text
       THEN CASE WHEN (r.meta->>'mdl')::numeric>=0 AND (r.meta->>'loq')::numeric>=0
           AND (r.val->>'canonical_value')::numeric>=greatest((r.meta->>'mdl')::numeric,(r.meta->>'loq')::numeric,0)
         THEN (r.val->>'canonical_value')::numeric END END AS measured
   FROM readings r WHERE r.n=1
 ), cfgs AS (SELECT DISTINCT r.parameter_config_id AS cfg FROM readings r),
 pairs AS (
   SELECT k.cfg,coalesce(d.meta->>'parameter_name',n.meta->>'parameter_name',k.cfg::text) AS label,
     CASE WHEN d.val->>'canonical_unit'=n.val->>'canonical_unit' THEN d.val->>'canonical_unit' END AS basis,
     n.measured AS nv,d.measured AS dv,
     CASE WHEN n.measured IS NULL OR d.measured IS NULL THEN 'Missing, ambiguous, censored or unapproved analytical evidence'
       WHEN n.batch_id IS NULL OR d.batch_id IS NULL OR n.batch_id<>d.batch_id THEN 'Matching analytical batch not recorded'
       WHEN n.meta IS DISTINCT FROM d.meta OR n.val->>'canonical_unit' IS DISTINCT FROM d.val->>'canonical_unit' THEN 'Approval-time analytical configuration differs'
       WHEN n.measured+d.measured=0 THEN 'RPD undefined when both results are zero'
       ELSE 'Not assessed: approved acceptance limit not configured' END AS note
   FROM cfgs k LEFT JOIN unique_readings n ON n.sample_id=native.id AND n.parameter_config_id=k.cfg
   LEFT JOIN unique_readings d ON d.sample_id=child.id AND d.parameter_config_id=k.cfg
 )
 SELECT p.cfg,p.label,p.basis,CASE WHEN p.basis IS NOT NULL THEN p.nv END,CASE WHEN p.basis IS NOT NULL THEN p.dv END,
   CASE WHEN p.note='Not assessed: approved acceptance limit not configured'
     THEN round(200*abs(p.nv-p.dv)/(p.nv+p.dv),4) END,p.note
 FROM pairs p ORDER BY p.label,p.cfg;
END;
$compare$;
REVOKE ALL ON FUNCTION public.get_duplicate_qc_comparison(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_duplicate_qc_comparison(uuid,uuid,uuid) TO authenticated;
