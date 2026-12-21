-- #23: revision-bound matrix spike evidence, advisory only. No acceptance or release changes.
CREATE OR REPLACE FUNCTION public.get_matrix_spike_qc_evidence(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_expected_paired_at timestamptz
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,native_value numeric,spike_value numeric,batch_id text,assessment text)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $spike$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); child public.samples%ROWTYPE; native public.samples%ROWTYPE;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
      OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
 END IF;
 SELECT s.* INTO child FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab
   AND s.sample_type='MS' AND s.status<>'cancelled' AND s.qc_parent_sample_id IS NOT DISTINCT FROM _expected_parent
   AND s.qc_paired_at IS NOT DISTINCT FROM _expected_paired_at;
 IF NOT FOUND THEN RAISE EXCEPTION 'Matrix spike relationship revision changed; refresh and retry' USING ERRCODE='PT409'; END IF;
 SELECT s.* INTO native FROM public.samples s WHERE s.id=child.qc_parent_sample_id AND s.organization_id=lab
   AND s.project_id=child.project_id AND s.matrix=child.matrix AND s.sample_type IN ('grab','composite') AND s.status<>'cancelled';
 IF NOT FOUND THEN RAISE EXCEPTION 'An explicit comparable native sample is required' USING ERRCODE='23514'; END IF;
 RETURN QUERY
 WITH readings AS (
   SELECT r.sample_id,r.parameter_config_id AS cfg,r.batch_id AS batch,r.status,r.approved_at,
     a.metadata AS meta,a.analytical_value AS val,
     count(*) OVER (PARTITION BY r.sample_id,r.parameter_config_id) AS n
   FROM public.results r LEFT JOIN public.result_approval_snapshots a
     ON a.result_id=r.id AND a.organization_id=lab AND a.sample_id=r.sample_id
     AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.organization_id=lab AND r.sample_id IN (child.id,native.id)
 ), evidence AS (
   SELECT r.*, CASE WHEN r.status='approved' AND r.approved_at IS NOT NULL
      AND r.val->'is_calculated'='false'::jsonb AND r.val->'is_below_mdl'='false'::jsonb
      AND r.val->'qualifier'='null'::jsonb AND jsonb_typeof(r.val->'canonical_value')='number'
      AND jsonb_typeof(r.meta->'mdl')='number' AND jsonb_typeof(r.meta->'loq')='number'
      AND r.meta->>'matrix'=child.matrix::text AND r.meta->>'parameter_config_id'=r.cfg::text
      AND r.val->>'canonical_unit'=r.meta->>'canonical_unit'
      -- Explicit mass concentration or mass fraction, with the exact same
      -- denominator and chemical/dry/wet reporting basis. No ppm inference.
      AND (r.meta->>'canonical_unit') ~ '^(ng|ug|µg|μg|mg|g|kg)/(L|mL|kg|g|m3|m³)( .+)?$'
      AND (r.val->>'entered_unit'=r.meta->>'canonical_unit'
        OR (jsonb_typeof(r.meta->'allowed_units')='array'
          AND (r.meta->'allowed_units') ? (r.val->>'entered_unit')
          AND public.measured_entry_unit_exponent(r.val->>'entered_unit',r.meta->>'canonical_unit') IS NOT NULL))
      AND length(r.val->>'entered_value')<=256
      AND (r.val->>'entered_value') ~ '^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$'
      AND abs(coalesce(substring(r.val->>'entered_value' from '[eE]([+-]?[0-9]+)$')::numeric,0))<=400
      AND left(upper(btrim(coalesce(r.meta->>'method_code',''))),5)<>'CALC_'
     THEN CASE WHEN (r.meta->>'mdl')::numeric>=0 AND (r.meta->>'loq')::numeric>=(r.meta->>'mdl')::numeric
      AND (r.val->>'canonical_value')::numeric>=greatest((r.meta->>'mdl')::numeric,(r.meta->>'loq')::numeric,0)
      AND (r.val->>'canonical_value')::numeric<=9007199254740991
      -- Reverify the exact decimal conversion from the immutable original
      -- measurement. Both readings and the documented dose use canonical units.
      AND (r.val->>'canonical_value')::numeric=(r.val->>'entered_value')::numeric
        * ('1e'||public.measured_entry_unit_exponent(r.val->>'entered_unit',r.meta->>'canonical_unit')::text)::numeric
      THEN (r.val->>'canonical_value')::numeric END END AS measured
   FROM readings r WHERE r.n=1
 ), cfgs AS (SELECT DISTINCT r.cfg FROM readings r), pairs AS (
   SELECT k.cfg,coalesce(s.meta->>'parameter_name',n.meta->>'parameter_name',k.cfg::text) AS label,
     n.val->>'canonical_unit' AS basis,n.measured AS nv,s.measured AS sv,n.batch::text AS batch,
     CASE WHEN n.measured IS NULL OR s.measured IS NULL THEN 'Missing, ambiguous, censored or unsupported approved concentration'
       WHEN nullif(btrim(n.batch::text),'') IS NULL OR nullif(btrim(s.batch::text),'') IS NULL OR n.batch<>s.batch THEN 'Matching analytical batch not recorded'
       WHEN n.meta IS DISTINCT FROM s.meta OR n.val->>'canonical_unit' IS DISTINCT FROM s.val->>'canonical_unit' THEN 'Approval-time analytical configuration differs'
       ELSE 'Comparable quantified evidence; added concentration required' END AS note
   FROM cfgs k LEFT JOIN evidence n ON n.sample_id=native.id AND n.cfg=k.cfg
   LEFT JOIN evidence s ON s.sample_id=child.id AND s.cfg=k.cfg
 )
 SELECT p.cfg,p.label,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.basis END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.nv END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.sv END,
   CASE WHEN p.note='Comparable quantified evidence; added concentration required' THEN p.batch END,p.note
 FROM pairs p ORDER BY p.label,p.cfg;
END;
$spike$;
REVOKE ALL ON FUNCTION public.get_matrix_spike_qc_evidence(uuid,uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_matrix_spike_qc_evidence(uuid,uuid,uuid,uuid,timestamptz) TO authenticated;

-- #23: append-only, exact approval-revision matrix spike assessment. No release authority.
CREATE TABLE public.qc_spike_assessments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 organization_id uuid NOT NULL REFERENCES public.organizations(id),
 sample_id uuid NOT NULL REFERENCES public.samples(id),
 native_sample_id uuid NOT NULL REFERENCES public.samples(id),
 parameter_config_id uuid NOT NULL REFERENCES public.parameter_configs(id),
 paired_at timestamptz NOT NULL,
 source_revisions jsonb NOT NULL CHECK(jsonb_typeof(source_revisions)='array' AND jsonb_array_length(source_revisions)=2),
 supersedes_id uuid REFERENCES public.qc_spike_assessments(id),
 added_text text NOT NULL,
 added_concentration numeric NOT NULL CHECK(added_concentration BETWEEN 1e-100 AND 9007199254740991),
 unit text NOT NULL,
 native_value numeric NOT NULL,
 spike_value numeric NOT NULL,
 batch_id text NOT NULL,
 recovery_percent numeric NOT NULL,
 limit_min numeric,
 limit_max numeric,
 limit_reference text,
 assessment text NOT NULL CHECK(assessment IN ('pass','fail','not_assessed')),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 1000),
 recorded_by uuid NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX qc_spike_assessment_current_idx ON public.qc_spike_assessments(organization_id,sample_id,parameter_config_id,paired_at,recorded_at DESC,id DESC);
-- A single initial record and a single successor per revision establish a non-forking
-- append-only assessment chain without relying on wall-clock ordering.
CREATE UNIQUE INDEX qc_spike_assessment_initial_idx ON public.qc_spike_assessments
 (organization_id,sample_id,parameter_config_id,paired_at,source_revisions) WHERE supersedes_id IS NULL;
CREATE UNIQUE INDEX qc_spike_assessment_successor_idx ON public.qc_spike_assessments
 (supersedes_id) WHERE supersedes_id IS NOT NULL;
CREATE FUNCTION public.reject_spike_assessment_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $immutable$
BEGIN
 RAISE EXCEPTION 'Recorded QC assessments are append-only' USING ERRCODE='42501';
END;
$immutable$;
REVOKE ALL ON FUNCTION public.reject_spike_assessment_mutation() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER reject_spike_assessment_mutation BEFORE UPDATE OR DELETE ON public.qc_spike_assessments
 FOR EACH ROW EXECUTE FUNCTION public.reject_spike_assessment_mutation();
ALTER TABLE public.qc_spike_assessments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.qc_spike_assessments FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON TABLE public.qc_spike_assessments TO authenticated;
CREATE POLICY qc_spike_qa_read ON public.qc_spike_assessments FOR SELECT TO authenticated
 USING (organization_id=public.get_my_org_id() AND public.has_role(auth.uid(),'qa_officer'::public.lab_role));

CREATE FUNCTION public.get_recorded_spike_qc_assessment(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_expected_paired_at timestamptz
) RETURNS TABLE(parameter_config_id uuid,parameter_name text,unit text,native_value numeric,spike_value numeric,batch_id text,
 assessment text,source_revisions jsonb,limit_min numeric,limit_max numeric,limit_reference text,recorded_id uuid,
 added_concentration text,recovery_percent text,recorded_status text,recorded_reason text,recorded_by uuid,recorded_at timestamptz)
 LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC'
AS $read$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Independent laboratory QA officer required' USING ERRCODE='42501';
 END IF;
 RETURN QUERY
 WITH evidence AS MATERIALIZED (
   SELECT * FROM public.get_matrix_spike_qc_evidence(actor,lab,_sample_id,_expected_parent,_expected_paired_at)
 ), current_sources AS (
   SELECT e.*,s.token,s.meta
   FROM evidence e
   LEFT JOIN LATERAL (
     SELECT jsonb_agg(jsonb_build_array(r.id,r.approved_at,r.approved_by) ORDER BY r.sample_id,r.id) AS token,
       (array_agg(a.metadata ORDER BY r.sample_id,r.id))[1] AS meta
     FROM public.results r JOIN public.result_approval_snapshots a
       ON a.result_id=r.id AND a.organization_id=lab AND a.sample_id=r.sample_id
       AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
     WHERE r.organization_id=lab AND r.sample_id IN (_sample_id,_expected_parent)
       AND r.parameter_config_id=e.parameter_config_id AND r.status='approved'
       AND e.assessment='Comparable quantified evidence; added concentration required'
     HAVING count(*)=2 AND count(DISTINCT r.sample_id)=2
   ) s ON true
 )
 SELECT e.parameter_config_id,e.parameter_name,e.unit,e.native_value,e.spike_value,e.batch_id,e.assessment,e.token,
   CASE WHEN jsonb_typeof(e.meta->'qc_limits'->'MS_min')='number' AND jsonb_typeof(e.meta->'qc_limits'->'MS_max')='number'
      AND nullif(btrim(e.meta->'qc_limits'->>'reference'),'') IS NOT NULL THEN (e.meta->'qc_limits'->>'MS_min')::numeric END,
   CASE WHEN jsonb_typeof(e.meta->'qc_limits'->'MS_min')='number' AND jsonb_typeof(e.meta->'qc_limits'->'MS_max')='number'
      AND nullif(btrim(e.meta->'qc_limits'->>'reference'),'') IS NOT NULL THEN (e.meta->'qc_limits'->>'MS_max')::numeric END,
   e.meta->'qc_limits'->>'reference',h.id,h.added_text,round(h.recovery_percent,4)::text,h.assessment,h.reason,h.recorded_by,h.recorded_at
 FROM current_sources e
 LEFT JOIN LATERAL (
   SELECT q.* FROM public.qc_spike_assessments q
   WHERE q.organization_id=lab AND q.sample_id=_sample_id AND q.native_sample_id=_expected_parent
     AND q.parameter_config_id=e.parameter_config_id AND q.paired_at=_expected_paired_at AND q.source_revisions=e.token
     AND NOT EXISTS (SELECT 1 FROM public.qc_spike_assessments successor
       WHERE successor.organization_id=lab AND successor.supersedes_id=q.id)
   ORDER BY q.recorded_at DESC,q.id DESC LIMIT 1
 ) h ON true
 ORDER BY e.parameter_name,e.parameter_config_id;
END;
$read$;
REVOKE ALL ON FUNCTION public.get_recorded_spike_qc_assessment(uuid,uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_recorded_spike_qc_assessment(uuid,uuid,uuid,uuid,timestamptz) TO authenticated;

CREATE FUNCTION public.record_spike_qc_assessment(
 _expected_actor uuid,_expected_lab uuid,_sample_id uuid,_expected_parent uuid,_expected_paired_at timestamptz,
 _parameter_config_id uuid,_source_revisions jsonb,_expected_record_id uuid,_added text,_unit text,_reason text
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC'
AS $write$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); project uuid; evidence record;
 dose numeric; numerator numeric; recovery numeric; verdict text; inserted uuid;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION 'QC recording requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
   OR NOT coalesce(public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
   RAISE EXCEPTION 'Independent laboratory QA officer required' USING ERRCODE='42501';
 END IF;
 IF _added IS NULL OR length(btrim(_added))>40 OR btrim(_added) !~ '^[+]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d{1,3})?$'
   OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 1 AND 1000 THEN
   RAISE EXCEPTION 'Positive documented concentration and reason required' USING ERRCODE='23514';
 END IF;
 dose:=btrim(_added)::numeric;
 IF dose NOT BETWEEN 1e-100 AND 9007199254740991 THEN
   RAISE EXCEPTION 'Added concentration outside supported numerical range' USING ERRCODE='23514';
 END IF;
 SELECT s.project_id INTO project FROM public.samples s WHERE s.id=_sample_id AND s.organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=project AND p.organization_id=lab
   AND p.status::text IN ('active','completed') AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unreleased laboratory project required' USING ERRCODE='42501'; END IF;
 -- Lock the same project before sample/result rows; recheck source and pair after locking.
 PERFORM 1 FROM public.samples s WHERE s.organization_id=lab AND s.project_id=project AND s.id IN (_sample_id,_expected_parent)
   ORDER BY s.id FOR NO KEY UPDATE;
 PERFORM 1 FROM public.results r WHERE r.organization_id=lab AND r.sample_id IN (_sample_id,_expected_parent)
   AND r.parameter_config_id=_parameter_config_id ORDER BY r.id FOR NO KEY UPDATE;
 IF _expected_paired_at IS NULL OR _source_revisions IS NULL OR EXISTS(
   SELECT 1 FROM public.samples s WHERE s.organization_id=lab AND s.id IN (_sample_id,_expected_parent)
    AND s.status IN ('cancelled','released')) THEN
   RAISE EXCEPTION 'Current unreleased comparable spike pair required' USING ERRCODE='23514';
 END IF;
 SELECT a.* INTO evidence FROM public.get_recorded_spike_qc_assessment(actor,lab,_sample_id,_expected_parent,_expected_paired_at) a
  WHERE a.parameter_config_id=_parameter_config_id;
 IF NOT FOUND OR evidence.source_revisions IS NULL OR evidence.source_revisions IS DISTINCT FROM _source_revisions
   OR evidence.recorded_id IS DISTINCT FROM _expected_record_id THEN
   RAISE EXCEPTION 'Spike evidence revision changed; refresh and retry' USING ERRCODE='40001';
 END IF;
 IF _unit IS NULL OR _unit IS DISTINCT FROM evidence.unit THEN
   RAISE EXCEPTION 'Added concentration must use the approved reporting unit' USING ERRCODE='23514';
 END IF;
 -- Approval-time metadata and source result approval identities are immutable. Refuse self-QC
 -- where the QA actor performed either measurement or technical review.
 IF EXISTS(SELECT 1 FROM public.results r JOIN public.result_approval_snapshots a
   ON a.result_id=r.id AND a.organization_id=lab AND a.sample_id=r.sample_id
   AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
   WHERE r.organization_id=lab AND r.sample_id IN (_sample_id,_expected_parent) AND r.parameter_config_id=_parameter_config_id
     AND (a.analytical_value->>'entered_by'=actor::text OR a.analytical_value->>'reviewed_by'=actor::text
       OR coalesce(a.analytical_value->'draft_handover_history','[]'::jsonb)
          @> jsonb_build_array(jsonb_build_object('from_actor',actor::text)))) THEN
   RAISE EXCEPTION 'Independent QA assessment required' USING ERRCODE='42501';
 END IF;
 numerator:=100*(evidence.spike_value-evidence.native_value);
 recovery:=numerator/dose;
 verdict:=CASE WHEN evidence.limit_min IS NULL OR evidence.limit_max IS NULL OR evidence.limit_reference IS NULL
   THEN 'not_assessed'
   WHEN numerator>=evidence.limit_min*dose AND numerator<=evidence.limit_max*dose THEN 'pass' ELSE 'fail' END;
 INSERT INTO public.qc_spike_assessments(organization_id,sample_id,native_sample_id,parameter_config_id,paired_at,source_revisions,supersedes_id,
   added_text,added_concentration,unit,native_value,spike_value,batch_id,recovery_percent,limit_min,limit_max,limit_reference,assessment,reason,recorded_by)
 VALUES(lab,_sample_id,_expected_parent,_parameter_config_id,_expected_paired_at,_source_revisions,_expected_record_id,
   btrim(_added),dose,_unit,evidence.native_value,evidence.spike_value,evidence.batch_id,recovery,evidence.limit_min,evidence.limit_max,evidence.limit_reference,verdict,btrim(_reason),actor)
 RETURNING id INTO inserted;
 RETURN inserted;
END;
$write$;
REVOKE ALL ON FUNCTION public.record_spike_qc_assessment(uuid,uuid,uuid,uuid,timestamptz,uuid,jsonb,uuid,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.record_spike_qc_assessment(uuid,uuid,uuid,uuid,timestamptz,uuid,jsonb,uuid,text,text,text) TO authenticated;
