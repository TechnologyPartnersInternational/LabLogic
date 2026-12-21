-- #34 VAL-07 / #23: opt-in method-specific QC blocking.
-- Analytical approval of QC specimens and their paired native evidence must
-- remain possible, otherwise duplicate/spike comparisons depend on their own
-- future approval. Known failing QC blocks other ordinary results in the same
-- project/configuration/analytical batch; the final project release additionally
-- refuses every opted-in registered QC comparison that is failed or unassessed.
-- No assumed QC frequency, no default threshold, no cross-project batch inference.
CREATE FUNCTION public.project_configured_qc_blockers(_project uuid,_lab uuid)
RETURNS TABLE(config_id uuid,qc_sample uuid,native_sample uuid,analytical_batch text,outcome text)
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $qc$
DECLARE q record; actor uuid:=auth.uid(); assessment_text text; verdict text; spike record; revisions jsonb;
BEGIN
 FOR q IN
   SELECT DISTINCT s.id AS sample_id,s.sample_type,s.qc_parent_sample_id AS parent_id,s.qc_paired_at AS paired_at,
     r.parameter_config_id AS cfg,nullif(btrim(r.batch_id::text),'') AS batch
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
 LOOP
   IF actor IS NULL OR public.get_my_org_id() IS DISTINCT FROM _lab
     OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor'::public.lab_role)
       OR public.has_role(actor,'qa_officer'::public.lab_role),false) THEN
     RAISE EXCEPTION 'Authorized laboratory QC reviewer required' USING ERRCODE='42501';
   END IF;
   verdict:='not_assessed';
   assessment_text:=NULL;
   IF q.batch IS NOT NULL THEN
     IF q.sample_type IN ('FB','TB','EB') THEN
       SELECT e.assessment INTO assessment_text
       FROM public.get_blank_qc_evidence(actor,_lab,q.sample_id,q.sample_type) e
       WHERE e.parameter_config_id=q.cfg AND e.batch_id=q.batch;
       verdict:=CASE WHEN assessment_text LIKE 'Pass:%' THEN 'pass'
                     WHEN assessment_text LIKE 'Fail:%' THEN 'fail' ELSE 'not_assessed' END;
     ELSIF q.parent_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.samples s WHERE s.id=q.parent_id AND s.organization_id=_lab AND s.project_id=_project
         AND s.sample_type IN ('grab','composite') AND s.status<>'cancelled'
         AND s.matrix=(SELECT child.matrix FROM public.samples child WHERE child.id=q.sample_id AND child.organization_id=_lab)
     ) THEN
       IF q.sample_type='DUP' THEN
         SELECT e.assessment INTO assessment_text
         FROM public.get_duplicate_qc_comparison(actor,_lab,q.sample_id) e WHERE e.parameter_config_id=q.cfg;
         verdict:=CASE WHEN assessment_text LIKE 'Pass:%' THEN 'pass'
                       WHEN assessment_text LIKE 'Fail:%' THEN 'fail' ELSE 'not_assessed' END;
       ELSIF q.sample_type='MS' AND q.paired_at IS NOT NULL THEN
         SELECT e.* INTO spike
         FROM public.get_matrix_spike_qc_evidence(actor,_lab,q.sample_id,q.parent_id,q.paired_at) e
         WHERE e.parameter_config_id=q.cfg AND e.batch_id=q.batch
           AND e.assessment='Comparable quantified evidence; added concentration required';
         IF FOUND THEN
           SELECT jsonb_agg(jsonb_build_array(r.id,r.approved_at,r.approved_by) ORDER BY r.sample_id,r.id)
           INTO revisions FROM public.results r JOIN public.result_approval_snapshots a
             ON a.result_id=r.id AND a.organization_id=_lab AND a.sample_id=r.sample_id
             AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
           WHERE r.organization_id=_lab AND r.sample_id IN (q.sample_id,q.parent_id)
             AND r.parameter_config_id=q.cfg AND r.status='approved'
           HAVING count(*)=2 AND count(DISTINCT r.sample_id)=2;
           SELECT a.assessment INTO assessment_text FROM public.qc_spike_assessments a
           WHERE a.organization_id=_lab AND a.sample_id=q.sample_id AND a.native_sample_id=q.parent_id
             AND a.parameter_config_id=q.cfg AND a.paired_at=q.paired_at AND a.source_revisions=revisions
             AND a.batch_id=q.batch AND NOT EXISTS (
               SELECT 1 FROM public.qc_spike_assessments successor
               WHERE successor.organization_id=_lab AND successor.supersedes_id=a.id)
           ORDER BY a.recorded_at DESC,a.id DESC LIMIT 1;
           verdict:=CASE WHEN assessment_text IN ('pass','fail') THEN assessment_text ELSE 'not_assessed' END;
         END IF;
       END IF;
     END IF;
   END IF;
   IF verdict<>'pass' THEN
     config_id:=q.cfg; qc_sample:=q.sample_id; native_sample:=q.parent_id; analytical_batch:=q.batch; outcome:=verdict;
     RETURN NEXT;
   END IF;
 END LOOP;
END;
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
       AND nullif(btrim(n.batch_id::text),'')=b.analytical_batch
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

-- #24: cancelled samples never inflate active completion or release evidence.
-- An actual terminal cancellation ledger is required. Existing approved evidence gates remain unchanged.
CREATE OR REPLACE FUNCTION public.project_release_evidence(_project_id uuid,_lab uuid)
RETURNS TABLE(total_samples bigint,completed_samples bigint,released_samples bigint,total_results bigint,approved_results bigint,all_approved boolean)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $evidence$
WITH sample_evidence AS (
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
        ) AS eligible,
        (SELECT count(*) FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab) AS n_results,
        (SELECT count(*) FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab AND r.status='approved') AS n_approved
 FROM public.samples s WHERE s.project_id=_project_id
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
 AND NOT EXISTS (SELECT 1 FROM public.project_configured_qc_blockers(_project_id,_lab))
FROM sample_evidence;
$evidence$;
REVOKE ALL ON FUNCTION public.project_release_evidence(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

