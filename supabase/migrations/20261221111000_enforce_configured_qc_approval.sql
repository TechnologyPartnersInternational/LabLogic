-- #34 VAL-07 / #23: opt-in method-specific QC blocking.
-- QC source approvals establish evidence, not batch acceptance. Confirmed
-- failures block unrelated ordinary results in the affected analytical batch.
-- The common final/scoped release predicate also requires applicable QC to pass.
-- This internal read uses explicit tenant/project constraints and immutable
-- approval identities, not auth.uid(): edge issuance checks the actor separately.
-- It is never granted to a client or service role. No mandatory QC frequency
-- or numerical threshold is invented.
CREATE FUNCTION public.project_configured_qc_blockers(_project uuid,_lab uuid)
RETURNS TABLE(config_id uuid,qc_sample uuid,native_sample uuid,analytical_batch text,outcome text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC'
AS $qc$
WITH configured AS MATERIALIZED (
 SELECT DISTINCT s.id AS qc_id,s.qc_parent_sample_id AS parent_id,s.qc_paired_at AS paired_at,
   s.sample_type AS kind,s.matrix,c.id AS cfg,
   CASE WHEN nullif(btrim(r.batch_id::text),'') IS NOT NULL THEN r.batch_id::text END AS batch,
   CASE s.sample_type WHEN 'FB' THEN c.qc_field_blank_max WHEN 'TB' THEN c.qc_trip_blank_max
     WHEN 'EB' THEN c.qc_equipment_blank_max WHEN 'DUP' THEN c.qc_duplicate_max_rpd END AS lim,
   c.qc_spike_min_recovery AS spike_min,c.qc_spike_max_recovery AS spike_max,btrim(c.qc_limit_reference) AS ref
 FROM public.samples s JOIN public.results r ON r.sample_id=s.id AND r.organization_id=_lab
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=_lab AND c.matrix=s.matrix
 WHERE s.project_id=_project AND s.organization_id=_lab AND s.status<>'cancelled'
   AND c.qc_block_on_failure AND
    CASE s.sample_type
      WHEN 'FB' THEN c.qc_field_blank_max IS NOT NULL
      WHEN 'TB' THEN c.qc_trip_blank_max IS NOT NULL
      WHEN 'EB' THEN c.qc_equipment_blank_max IS NOT NULL
      WHEN 'DUP' THEN c.qc_duplicate_max_rpd IS NOT NULL
      WHEN 'MS' THEN c.qc_spike_min_recovery IS NOT NULL AND c.qc_spike_max_recovery IS NOT NULL
      ELSE false END
), readings AS MATERIALIZED (
 SELECT r.id,r.sample_id,r.parameter_config_id AS cfg,r.batch_id::text AS batch,r.approved_at,r.approved_by,
   s.sample_type,s.matrix,r.canonical_unit AS unit,a.metadata AS meta,
   count(*) OVER (PARTITION BY r.sample_id,r.parameter_config_id) AS n,
   CASE WHEN r.status='approved' AND r.approved_at IS NOT NULL AND r.approved_by IS NOT NULL
      AND r.is_calculated IS FALSE AND r.qualifier IS NULL AND r.is_below_mdl IS FALSE
      AND a.analytical_value->'is_calculated'='false'::jsonb AND a.analytical_value->'qualifier'='null'::jsonb
      AND a.analytical_value->'is_below_mdl'='false'::jsonb
      AND a.analytical_value->>'revision_number' IS NOT DISTINCT FROM r.revision_number::text
      AND a.analytical_value->>'entered_value' IS NOT DISTINCT FROM r.entered_value
      AND a.analytical_value->>'entered_unit' IS NOT DISTINCT FROM r.entered_unit
      AND a.analytical_value->>'canonical_unit'=r.canonical_unit
      AND a.analytical_value->'canonical_value'=to_jsonb(r.canonical_value)
      AND a.metadata->>'canonical_unit'=r.canonical_unit AND nullif(btrim(r.canonical_unit),'') IS NOT NULL
      AND a.metadata->>'matrix'=s.matrix::text AND a.metadata->>'parameter_config_id'=r.parameter_config_id::text
      AND jsonb_typeof(a.metadata->'mdl')='number' AND jsonb_typeof(a.metadata->'loq')='number'
      AND a.metadata->'qc_limits'->'block_on_failure'='true'::jsonb
   THEN CASE WHEN (a.metadata->>'mdl')::numeric>=0
        AND (a.metadata->>'loq')::numeric>=(a.metadata->>'mdl')::numeric
        AND r.canonical_value>=greatest((a.metadata->>'mdl')::numeric,(a.metadata->>'loq')::numeric,0)
        THEN r.canonical_value END END AS measured
 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=_lab
 LEFT JOIN public.result_approval_snapshots a ON a.result_id=r.id AND a.organization_id=_lab AND a.sample_id=s.id
   AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
 WHERE r.organization_id=_lab AND s.project_id=_project AND s.status<>'cancelled'
   AND EXISTS(SELECT 1 FROM configured q WHERE q.cfg=r.parameter_config_id AND r.sample_id IN (q.qc_id,q.parent_id))
), paired AS (
 SELECT q.*,d.measured AS dv,n.measured AS nv,d.unit,d.meta,
   n.meta AS native_meta,n.unit AS native_unit,n.batch AS native_batch,n.matrix AS native_matrix,n.sample_type AS native_kind,
   d.batch AS qc_batch,
   CASE WHEN d.sample_id<n.sample_id THEN jsonb_build_array(
      jsonb_build_array(d.id,d.approved_at,d.approved_by),jsonb_build_array(n.id,n.approved_at,n.approved_by))
     WHEN n.sample_id<d.sample_id THEN jsonb_build_array(
      jsonb_build_array(n.id,n.approved_at,n.approved_by),jsonb_build_array(d.id,d.approved_at,d.approved_by))
     END AS token
 FROM configured q LEFT JOIN readings d ON d.sample_id=q.qc_id AND d.cfg=q.cfg AND d.n=1
 LEFT JOIN readings n ON n.sample_id=q.parent_id AND n.cfg=q.cfg AND n.n=1
), verdicts AS (
 SELECT q.*,CASE
   WHEN q.batch IS NULL OR q.qc_batch IS DISTINCT FROM q.batch OR q.dv IS NULL OR nullif(q.ref,'') IS NULL
      OR q.meta->'qc_limits'->>'reference' IS DISTINCT FROM q.ref THEN 'not_assessed'
   WHEN q.kind IN ('FB','TB','EB') THEN
     CASE WHEN q.meta->'qc_limits'->q.kind=to_jsonb(q.lim)
       THEN CASE WHEN q.dv<=q.lim THEN 'pass' ELSE 'fail' END ELSE 'not_assessed' END
   WHEN q.nv IS NULL OR q.native_kind NOT IN ('grab','composite') OR q.native_matrix IS DISTINCT FROM q.matrix
      OR q.native_batch IS DISTINCT FROM q.batch OR q.native_unit IS DISTINCT FROM q.unit
      OR q.native_meta IS DISTINCT FROM q.meta THEN 'not_assessed'
   WHEN q.kind='DUP' THEN
     CASE WHEN q.nv+q.dv>0 AND q.meta->'qc_limits'->'DUP'=to_jsonb(q.lim)
       THEN CASE WHEN 200*abs(q.nv-q.dv)<=q.lim*(q.nv+q.dv) THEN 'pass' ELSE 'fail' END ELSE 'not_assessed' END
   WHEN q.kind='MS' AND q.paired_at IS NOT NULL
     AND q.meta->'qc_limits'->'MS_min'=to_jsonb(q.spike_min)
     AND q.meta->'qc_limits'->'MS_max'=to_jsonb(q.spike_max) THEN
       coalesce((SELECT CASE
         WHEN 100*(q.dv-q.nv)>=q.spike_min*a.added_concentration
          AND 100*(q.dv-q.nv)<=q.spike_max*a.added_concentration THEN 'pass' ELSE 'fail' END
       FROM public.qc_spike_assessments a
       WHERE a.organization_id=_lab AND a.sample_id=q.qc_id AND a.native_sample_id=q.parent_id
         AND a.parameter_config_id=q.cfg AND a.paired_at=q.paired_at AND a.source_revisions=q.token
         AND a.batch_id=q.batch AND a.unit=q.unit AND a.native_value=q.nv AND a.spike_value=q.dv
         AND a.limit_min=q.spike_min AND a.limit_max=q.spike_max AND a.limit_reference=q.ref
         AND a.assessment IN ('pass','fail') AND NOT EXISTS(
           SELECT 1 FROM public.qc_spike_assessments successor WHERE successor.organization_id=_lab AND successor.supersedes_id=a.id)
       ORDER BY a.recorded_at DESC,a.id DESC LIMIT 1),'not_assessed')
   ELSE 'not_assessed' END AS verdict
 FROM paired q
)
SELECT q.cfg,q.qc_id,q.parent_id,q.batch,q.verdict FROM verdicts q WHERE q.verdict<>'pass';
$qc$;
REVOKE ALL ON FUNCTION public.project_configured_qc_blockers(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Existing result workflow obtains the parent project lock before transition;
-- run after the statement-level immutable approval snapshot capture so even a
-- mixed approval request sees the exact new QC evidence. Any refusal rolls the
-- whole statement back, including the snapshots and audit writes.
CREATE FUNCTION public.guard_configured_qc_approval()
RETURNS trigger LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $guard$
DECLARE target record;
BEGIN
 FOR target IN
   SELECT DISTINCT s.project_id,n.organization_id
   FROM qc_approval_new n JOIN qc_approval_old o ON o.id=n.id
   JOIN public.samples s ON s.id=n.sample_id AND s.organization_id=n.organization_id
   JOIN public.parameter_configs c ON c.id=n.parameter_config_id AND c.organization_id=n.organization_id
   WHERE o.status='reviewed' AND n.status='approved' AND c.qc_block_on_failure
     AND s.sample_type IN ('grab','composite')
 LOOP
   IF EXISTS (
     SELECT 1 FROM public.project_configured_qc_blockers(target.project_id,target.organization_id) b
     JOIN qc_approval_new n ON n.parameter_config_id=b.config_id AND n.organization_id=target.organization_id
       AND n.batch_id::text=b.analytical_batch
     JOIN qc_approval_old o ON o.id=n.id
     JOIN public.samples s ON s.id=n.sample_id AND s.organization_id=n.organization_id AND s.project_id=target.project_id
     WHERE b.outcome='fail' AND o.status='reviewed' AND n.status='approved'
       AND s.sample_type IN ('grab','composite') AND b.native_sample IS DISTINCT FROM n.sample_id
   ) THEN
     RAISE EXCEPTION 'Configured QC failure blocks batch approval' USING ERRCODE='23514';
   END IF;
 END LOOP;
 RETURN NULL;
END;
$guard$;
REVOKE ALL ON FUNCTION public.guard_configured_qc_approval() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zzzz_guard_configured_qc_approval AFTER UPDATE ON public.results
 REFERENCING OLD TABLE AS qc_approval_old NEW TABLE AS qc_approval_new
 FOR EACH STATEMENT EXECUTE FUNCTION public.guard_configured_qc_approval();

CREATE OR REPLACE FUNCTION public.project_release_evidence_for_scope(_project_id uuid,_lab uuid,_sample_ids uuid[])
RETURNS TABLE(total_samples bigint,completed_samples bigint,released_samples bigint,total_results bigint,approved_results bigint,all_approved boolean)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $evidence$
WITH qc_blockers AS MATERIALIZED (
 SELECT * FROM public.project_configured_qc_blockers(_project_id,_lab)
), sample_evidence AS (
 SELECT s.organization_id IS NOT DISTINCT FROM _lab AS own_sample,
        s.status='released' AS released,
        NOT (
          s.organization_id IS DISTINCT FROM _lab OR s.status='cancelled'
         OR NOT EXISTS (SELECT 1 FROM public.results r WHERE r.sample_id=s.id)
         OR EXISTS (
           SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND (
             r.organization_id IS DISTINCT FROM _lab OR r.status<>'approved'
             OR nullif(btrim(r.entered_value),'') IS NULL
             OR (r.is_calculated IS NOT TRUE AND EXISTS (
                SELECT 1 FROM public.parameter_configs rc JOIN public.methods rm ON rm.id=rc.method_id AND rm.organization_id=_lab
                WHERE rc.id=r.parameter_config_id AND rc.organization_id=_lab AND upper(btrim(rm.code)) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2')))
             OR (r.is_calculated IS NOT TRUE AND EXISTS (
                SELECT 1 FROM public.result_approval_snapshots ap
                WHERE ap.result_id=r.id AND ap.organization_id=_lab AND ap.sample_id=r.sample_id
                  AND ap.approved_at=r.approved_at AND ap.approved_by=r.approved_by
                  AND upper(btrim(ap.metadata->>'method_code')) IN ('CALC_TH','CALC_CA_H','CALC_MG_H','CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN','CALC_TDS_EC','CALC_SAR','CALC_LSI','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_OH','CALC_FREE_CO2')))
             OR (r.is_calculated AND (NOT public.hardness_provenance_current(r.id,r.calculation_provenance_id,false)
               OR NOT EXISTS (SELECT 1 FROM public.result_calculation_provenance cp WHERE cp.id=r.calculation_provenance_id
                 AND cp.result_id=r.id AND cp.organization_id=_lab AND cp.sample_id=r.sample_id
                 AND cp.output_value=r.canonical_value AND cp.output_value::text=r.entered_value
                 AND cp.output_unit=r.canonical_unit AND cp.output_unit=r.entered_unit)))
             -- A status alone is insufficient. The exact current approval must
             -- already be usable as certificate evidence before locking the project.
             OR r.is_calculated IS NULL
             OR NOT EXISTS (
                SELECT 1 FROM public.result_approval_snapshots ap
                WHERE ap.result_id=r.id AND ap.organization_id=_lab AND ap.sample_id=r.sample_id
                  AND ap.approved_at=r.approved_at AND ap.approved_by=r.approved_by
                  AND nullif(btrim(ap.approver_name),'') IS NOT NULL
                  AND ap.analytical_value->>'revision_number' IS NOT DISTINCT FROM r.revision_number::text
                  AND ap.analytical_value->>'canonical_unit' IS NOT DISTINCT FROM r.canonical_unit
                  AND ap.analytical_value->>'entered_value' IS NOT DISTINCT FROM r.entered_value
                  AND ap.analytical_value->>'entered_unit' IS NOT DISTINCT FROM r.entered_unit
                  AND ap.analytical_value->'canonical_value' IS NOT DISTINCT FROM coalesce(to_jsonb(r.canonical_value),'null'::jsonb)
                  AND ap.analytical_value->>'qualifier' IS NOT DISTINCT FROM r.qualifier
                  AND ap.analytical_value->>'is_below_mdl' IS NOT DISTINCT FROM r.is_below_mdl::text
                  AND ap.analytical_value->>'is_calculated' IS NOT DISTINCT FROM r.is_calculated::text
                  AND (r.is_calculated IS NOT TRUE OR ap.analytical_value->>'calculation_provenance_id' IS NOT DISTINCT FROM r.calculation_provenance_id::text)
             )
             OR r.entered_by IS NULL OR r.reviewed_by IS NULL OR r.reviewed_at IS NULL
             OR r.approved_by IS NULL OR r.approved_at IS NULL
             OR r.entered_by=r.reviewed_by OR r.entered_by=r.approved_by OR r.reviewed_by=r.approved_by
             OR NOT EXISTS (
               SELECT 1 FROM public.parameter_configs c WHERE c.id=r.parameter_config_id AND c.organization_id=_lab AND c.matrix=s.matrix
             )
           )
         )
        ) AND NOT EXISTS (
          SELECT 1 FROM qc_blockers b WHERE b.qc_sample=s.id OR b.native_sample=s.id OR EXISTS (
            SELECT 1 FROM public.results r WHERE r.organization_id=_lab AND r.sample_id=s.id
              AND r.parameter_config_id=b.config_id AND (b.analytical_batch IS NULL OR r.batch_id::text=b.analytical_batch)
          )
        ) AS eligible,
        (SELECT count(*) FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab) AS n_results,
        (SELECT count(*) FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab AND r.status='approved') AS n_approved
 FROM public.samples s WHERE s.project_id=_project_id AND (_sample_ids IS NULL OR s.id=ANY(_sample_ids))
 AND (s.status<>'cancelled' OR s.organization_id IS DISTINCT FROM _lab OR NOT EXISTS (
  SELECT 1 FROM public.sample_cancellation_requests q JOIN public.sample_cancellation_authorizations a
   ON a.request_id=q.id AND a.organization_id=q.organization_id AND a.action='cancelled'
  WHERE q.sample_id=s.id AND q.organization_id=_lab))
)
SELECT count(*) FILTER (WHERE own_sample),
       count(*) FILTER (WHERE own_sample AND eligible),
       count(*) FILTER (WHERE own_sample AND released),
       coalesce(sum(n_results) FILTER (WHERE own_sample),0)::bigint,
       coalesce(sum(n_approved) FILTER (WHERE own_sample),0)::bigint,
       count(*)>0 AND coalesce(bool_and(eligible),false)
FROM sample_evidence;
$evidence$;
REVOKE ALL ON FUNCTION public.project_release_evidence_for_scope(uuid,uuid,uuid[]) FROM PUBLIC,anon,authenticated,service_role;
-- All final and scoped readiness now share exactly the same evidence predicate.
CREATE OR REPLACE FUNCTION public.project_release_evidence(_project_id uuid,_lab uuid)
RETURNS TABLE(total_samples bigint,completed_samples bigint,released_samples bigint,total_results bigint,approved_results bigint,all_approved boolean)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT * FROM public.project_release_evidence_for_scope(_project_id,_lab,NULL)
$$;
REVOKE ALL ON FUNCTION public.project_release_evidence(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.scoped_report_token(_lab uuid,_project uuid) RETURNS text
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $$
DECLARE evidence jsonb;
BEGIN
 IF (SELECT count(*) FROM public.samples s WHERE s.project_id=_project)>500
 OR (SELECT count(*) FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id=_project)>10000 THEN
   RAISE EXCEPTION 'Scoped report project exceeds interactive evidence limit' USING ERRCODE='54000';
 END IF;
 SELECT jsonb_build_object('project',to_jsonb(p),'samples',(SELECT jsonb_agg(to_jsonb(s) ORDER BY s.id)
   FROM public.samples s WHERE s.project_id=p.id),
   'result_revisions',(SELECT jsonb_agg(jsonb_build_array(r.id,r.sample_id,r.organization_id,r.revision_number,r.status,r.updated_at,r.approved_at,r.approved_by) ORDER BY r.id)
     FROM public.results r JOIN public.samples s ON s.id=r.sample_id WHERE s.project_id=p.id),
   'qc_assessment_revisions',(SELECT jsonb_agg(jsonb_build_array(a.id,a.source_revisions,a.supersedes_id,a.paired_at) ORDER BY a.id)
     FROM public.qc_spike_assessments a JOIN public.samples s ON s.id=a.sample_id AND s.organization_id=_lab
     WHERE a.organization_id=_lab AND s.project_id=p.id))
 INTO evidence FROM public.projects p WHERE p.id=_project AND p.organization_id=_lab;
 IF evidence IS NULL THEN RAISE EXCEPTION 'Project unavailable' USING ERRCODE='42501'; END IF;
 RETURN encode(pg_catalog.sha256(convert_to(evidence::text,'UTF8')),'hex');
END;
$$;
REVOKE ALL ON FUNCTION public.scoped_report_token(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

