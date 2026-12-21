-- #15 REP-06: issue a separate, linked artifact only from independently
-- approved correction candidates. Never reopen or rewrite released results.
ALTER TABLE public.analytical_amendment_requests ADD COLUMN completed_at timestamptz,
 ADD COLUMN completed_by uuid, ADD COLUMN completed_version integer,
 ADD CONSTRAINT analytical_amendment_completion CHECK(
 (completed_at IS NULL AND completed_by IS NULL AND completed_version IS NULL)
 OR (completed_at IS NOT NULL AND completed_by IS NOT NULL AND completed_version=source_version+1 AND cancelled_at IS NULL));
DROP INDEX public.analytical_amendment_one_open_per_project;
CREATE UNIQUE INDEX analytical_amendment_one_open_per_project ON public.analytical_amendment_requests(project_id)
 WHERE cancelled_at IS NULL AND completed_at IS NULL;

-- Distribution is not implied by issuance; legacy recipient identity must be
-- reconciled from actual dispatch records before any notice is marked delivered.
CREATE TABLE public.analytical_amendment_distribution (
 request_id uuid PRIMARY KEY REFERENCES public.analytical_amendment_requests(id) ON DELETE RESTRICT,
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 project_id uuid NOT NULL,
 version integer NOT NULL,
 source_pdf_sha256 text NOT NULL CHECK(source_pdf_sha256 ~ '^[a-f0-9]{64}$'),
 amended_pdf_sha256 text NOT NULL CHECK(amended_pdf_sha256 ~ '^[a-f0-9]{64}$'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(project_id,version) REFERENCES public.issued_certificate_amendments(project_id,version) ON DELETE RESTRICT
);
ALTER TABLE public.analytical_amendment_distribution ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.analytical_amendment_distribution FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_analytical_amendment_distribution BEFORE UPDATE OR DELETE ON public.analytical_amendment_distribution
 FOR EACH ROW EXECUTE FUNCTION public.guard_analytical_amendment_candidate();

CREATE FUNCTION public.analytical_amendment_ready(_request uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $ready$
 SELECT coalesce((SELECT a.cancelled_at IS NULL AND a.completed_at IS NULL AND NOT EXISTS(
 SELECT 1 FROM jsonb_array_elements(a.source_rows) v
 LEFT JOIN LATERAL(SELECT c.revision FROM public.analytical_amendment_candidates c
   WHERE c.request_id=a.id AND c.result_id=(v->>'result_id')::uuid ORDER BY c.revision DESC LIMIT 1) c ON true
 WHERE public.analytical_amendment_review_state(a.id,(v->>'result_id')::uuid,c.revision)->>'stage' IS DISTINCT FROM 'approved')
 FROM public.analytical_amendment_requests a WHERE a.id=_request),false)
$ready$;
REVOKE ALL ON FUNCTION public.analytical_amendment_ready(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.get_analytical_amendment_register_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE lab uuid; latest record; answer jsonb;
BEGIN
 lab:=public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 SELECT * INTO latest FROM public.analytical_amendment_latest(lab,_project_id);
 IF NOT FOUND THEN RAISE EXCEPTION 'Issued certificate required' USING ERRCODE='23514'; END IF;
 SELECT jsonb_build_object('actor_id',auth.uid(),'organization_id',lab,'project_id',_project_id,
 'version',latest.version,'pdf_sha256',latest.pdf_sha256,'include_calculated',latest.manifest->'include_calculated',
 'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',v->>'result_id','sample',v->>'sample_id',
 'parameter',v->'metadata'->>'parameter_name','value',v->'analytical_value'->>'entered_value',
 'unit',v->'analytical_value'->>'entered_unit','calculated',v->'analytical_value'->'is_calculated') ORDER BY v->>'sample_id',v->>'result_id')
 FROM jsonb_array_elements(latest.manifest->'results') v),'[]'::jsonb),
 'requests',coalesce((SELECT jsonb_agg(jsonb_build_object('id',a.id,'source_version',a.source_version,
 'source_pdf_sha256',a.source_pdf_sha256,'reason',a.reason,'requested_by',a.requested_by,'requested_at',a.requested_at,
 'result_ids',(SELECT jsonb_agg(v->>'result_id' ORDER BY v->>'result_id') FROM jsonb_array_elements(a.source_rows) v),
 'cancelled_by',a.cancelled_by,'cancelled_at',a.cancelled_at,'cancellation_reason',a.cancellation_reason,
 'completed_at',a.completed_at,'completed_version',a.completed_version,'ready',public.analytical_amendment_ready(a.id),
 'recipient_reconciliation_required',EXISTS(SELECT 1 FROM public.analytical_amendment_distribution d WHERE d.request_id=a.id))
 ORDER BY a.requested_at DESC,a.id) FROM public.analytical_amendment_requests a WHERE a.organization_id=lab AND a.project_id=_project_id),'[]'::jsonb))
 INTO answer;
 IF octet_length(answer::text)>5000000 THEN RAISE EXCEPTION 'Amendment register too large' USING ERRCODE='54000'; END IF;
 RETURN answer;
END;
$$;

CREATE OR REPLACE FUNCTION public.request_analytical_amendment_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_request_id uuid,_source_version integer,
 _source_pdf_sha256 text,_result_ids uuid[],_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $$
DECLARE lab uuid; latest record; selected jsonb; why text:=btrim(_reason);
BEGIN
 lab:=public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Read committed required' USING ERRCODE='25001'; END IF;
 IF _request_id IS NULL OR _source_version IS NULL OR _source_version NOT BETWEEN 1 AND 999 OR
 _source_pdf_sha256 IS NULL OR _source_pdf_sha256 !~ '^[a-f0-9]{64}$' OR
 why IS NULL OR length(why) NOT BETWEEN 1 AND 2000 OR _result_ids IS NULL OR cardinality(_result_ids) NOT BETWEEN 1 AND 500
 OR (SELECT count(DISTINCT i) FROM unnest(_result_ids) i)<>cardinality(_result_ids) THEN
  RAISE EXCEPTION 'Exact issued version, result selection and reason required' USING ERRCODE='22023';
 END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
 PERFORM public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 SELECT * INTO latest FROM public.analytical_amendment_latest(lab,_project_id);
 IF NOT FOUND OR latest.version IS DISTINCT FROM _source_version OR latest.pdf_sha256 IS DISTINCT FROM _source_pdf_sha256 THEN
  RAISE EXCEPTION 'Issued version changed; reload before requesting correction' USING ERRCODE='40001';
 END IF;
 SELECT jsonb_agg(v ORDER BY v->>'result_id') INTO selected FROM jsonb_array_elements(latest.manifest->'results') v
 WHERE (v->>'result_id')::uuid=ANY(_result_ids);
 IF coalesce(jsonb_array_length(selected),0)<>cardinality(_result_ids) OR
 EXISTS(SELECT 1 FROM jsonb_array_elements(selected) v WHERE NOT EXISTS(
  SELECT 1 FROM public.results r JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=r.organization_id
  WHERE r.id=(v->>'result_id')::uuid AND r.organization_id=lab AND s.project_id=_project_id AND s.status='released')) THEN
  RAISE EXCEPTION 'Selected results are not in the confirmed issued version' USING ERRCODE='23514';
 END IF;
 -- Idempotent recovery only for the same exact authenticated request.
 IF EXISTS(SELECT 1 FROM public.analytical_amendment_requests a WHERE a.id=_request_id AND a.organization_id=lab
 AND a.project_id=_project_id AND a.requested_by=auth.uid() AND a.source_version=_source_version
 AND a.source_pdf_sha256=_source_pdf_sha256 AND a.source_rows=selected AND a.reason=why AND a.cancelled_at IS NULL AND a.completed_at IS NULL) THEN
  RETURN _request_id;
 END IF;
 IF EXISTS(SELECT 1 FROM public.analytical_amendment_requests a WHERE a.project_id=_project_id AND a.cancelled_at IS NULL AND a.completed_at IS NULL) THEN
  RAISE EXCEPTION 'A correction request is already open; review it before creating another' USING ERRCODE='23505';
 END IF;
 INSERT INTO public.analytical_amendment_requests(id,organization_id,project_id,source_version,source_pdf_sha256,source_rows,reason,requested_by)
 VALUES(_request_id,lab,_project_id,_source_version,_source_pdf_sha256,selected,why,auth.uid());
 RETURN _request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_analytical_amendment_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_request_id uuid,_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $$
DECLARE lab uuid; why text:=btrim(_reason);
BEGIN
 lab:=public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Read committed required' USING ERRCODE='25001'; END IF;
 IF _request_id IS NULL OR why IS NULL OR length(why) NOT BETWEEN 1 AND 2000 THEN
  RAISE EXCEPTION 'Request and cancellation reason required' USING ERRCODE='22023';
 END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
 PERFORM public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 UPDATE public.analytical_amendment_requests SET cancelled_by=auth.uid(),cancelled_at=clock_timestamp(),cancellation_reason=why
 WHERE id=_request_id AND organization_id=lab AND project_id=_project_id AND cancelled_at IS NULL AND completed_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Open correction request unavailable' USING ERRCODE='40001'; END IF;
 RETURN _request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.analytical_amendment_analyst_rows(_lab uuid,_project_id uuid,_department_id uuid)
RETURNS TABLE(request_id uuid,result_id uuid,source_version integer,source_pdf_sha256 text,source_row jsonb,
 sample_label text,parameter_config_id uuid,request_reason text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $rows$
 SELECT a.id,r.id,a.source_version,a.source_pdf_sha256,v,s.sample_id,r.parameter_config_id,a.reason
 FROM public.analytical_amendment_requests a
 CROSS JOIN LATERAL jsonb_array_elements(a.source_rows) v
 CROSS JOIN LATERAL public.analytical_amendment_latest(_lab,_project_id) latest
 JOIN public.results r ON r.id=(v->>'result_id')::uuid AND r.organization_id=_lab
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=_lab AND s.project_id=_project_id
 JOIN public.parameter_configs c ON c.id=r.parameter_config_id AND c.organization_id=_lab AND c.matrix=s.matrix
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=_lab
 JOIN public.departments d ON d.id=_department_id AND d.organization_id=_lab
 WHERE a.organization_id=_lab AND a.project_id=_project_id AND a.cancelled_at IS NULL AND a.completed_at IS NULL
 AND a.source_version=latest.version AND a.source_pdf_sha256=latest.pdf_sha256
 AND s.status='released' AND r.status='approved' AND r.is_calculated IS NOT TRUE
 AND v->'analytical_value'->>'is_calculated'='false'
 AND r.entered_by=auth.uid() AND public.result_department_role(r.parameter_config_id,false)
 AND (p.department_id=d.id OR (p.department_id IS NULL AND replace(d.slug,'-','_') IN ('wet_chemistry','instrumentation','microbiology')
  AND p.lab_section::text=replace(d.slug,'-','_')))
 AND (v->'metadata'->>'parameter_config_id')::uuid=r.parameter_config_id
$rows$;

CREATE OR REPLACE FUNCTION public.analytical_amendment_candidate_context(_request uuid,_result uuid,_revision integer)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $context$
 SELECT jsonb_build_object(
  'candidate',to_jsonb(c),'request_reason',a.reason,'sample_id',s.id,'sample_label',s.sample_id,'matrix',s.matrix,
  'source_version',a.source_version,'source_pdf_sha256',a.source_pdf_sha256,
  'cohort',coalesce((
    SELECT jsonb_agg(jsonb_build_object('id',rr.id,'sample_id',rr.sample_id,'updated_at',rr.updated_at,
     'config_id',rc.id,'department_id',rp.department_id,'lab_section',rp.lab_section,
     'entered_value',coalesce(cc.proposed_value->>'entered_value',issued.issued_row->'analytical_value'->>'entered_value',rr.entered_value),
     'entered_unit',coalesce(cc.proposed_value->>'entered_unit',issued.issued_row->'analytical_value'->>'entered_unit',rr.entered_unit),
     'canonical_value',CASE WHEN cc.proposed_value IS NOT NULL THEN cc.proposed_value->'canonical_value'
      WHEN issued.issued_row IS NOT NULL THEN issued.issued_row->'analytical_value'->'canonical_value' ELSE to_jsonb(rr.canonical_value) END,
     'canonical_unit',coalesce(cc.proposed_value->>'canonical_unit',issued.issued_row->'analytical_value'->>'canonical_unit',rr.canonical_unit),
     'is_below_mdl',CASE WHEN cc.proposed_value IS NOT NULL THEN cc.proposed_value->'is_below_mdl'
      WHEN issued.issued_row IS NOT NULL THEN issued.issued_row->'analytical_value'->'is_below_mdl' ELSE to_jsonb(rr.is_below_mdl) END,
     'qualifier',CASE WHEN cc.proposed_value IS NOT NULL THEN cc.proposed_value->'qualifier'
      WHEN issued.issued_row IS NOT NULL THEN issued.issued_row->'analytical_value'->'qualifier' ELSE to_jsonb(rr.qualifier) END,
     'is_calculated',rr.is_calculated,'config_version',rc.updated_at,'parameter_version',to_jsonb(rp),
     'parameter_config',jsonb_build_object('matrix',rc.matrix,'mdl',rc.mdl,'loq',rc.loq,'canonical_unit',rc.canonical_unit,
      'parameter',jsonb_build_object('id',rp.id,'name',rp.name,'abbreviation',rp.abbreviation,'analyte_group',rp.analyte_group)))
     ORDER BY rr.id)
    FROM public.results rr JOIN public.parameter_configs rc ON rc.id=rr.parameter_config_id AND rc.organization_id=c.organization_id
    JOIN public.parameters rp ON rp.id=rc.parameter_id AND rp.organization_id=c.organization_id
    LEFT JOIN LATERAL(SELECT v AS issued_row FROM jsonb_array_elements(latest.manifest->'results') v WHERE v->>'result_id'=rr.id::text LIMIT 1) issued ON true
    LEFT JOIN LATERAL(SELECT y.proposed_value FROM public.analytical_amendment_candidates y
     WHERE y.request_id=c.request_id AND y.result_id=rr.id AND y.organization_id=c.organization_id ORDER BY y.revision DESC LIMIT 1) cc ON true
    WHERE rr.sample_id=s.id AND rr.organization_id=c.organization_id),'[]'::jsonb),
  'flags',coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.validation_errors v
    JOIN public.results rr ON rr.id=v.result_id AND rr.organization_id=c.organization_id
    WHERE rr.sample_id=s.id AND v.organization_id=c.organization_id),'[]'::jsonb),
  'rules',coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.validation_rule_configs v
    WHERE v.organization_id=c.organization_id),'[]'::jsonb),
  'calculation_rules',coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.calculation_rule_configs v
    WHERE v.organization_id=c.organization_id),'[]'::jsonb),
  'blockers',to_jsonb(array_remove(ARRAY[
   CASE WHEN (SELECT to_jsonb(cfg) FROM (SELECT pc.*,p.result_type::text AS result_type,p.department_id,m.code AS method_code,m.name AS method_name
      FROM public.parameter_configs pc JOIN public.parameters p ON p.id=pc.parameter_id AND p.organization_id=c.organization_id
      JOIN public.methods m ON m.id=pc.method_id AND m.organization_id=c.organization_id
      WHERE pc.id=r.parameter_config_id AND pc.organization_id=c.organization_id) cfg) IS DISTINCT FROM c.method_context
    THEN 'Method configuration changed; record a new candidate against approved configuration' END,
   CASE WHEN EXISTS(SELECT 1 FROM public.validation_errors ve JOIN public.results rr ON rr.id=ve.result_id AND rr.organization_id=c.organization_id
      WHERE rr.sample_id=s.id AND ve.organization_id=c.organization_id AND ve.resolved IS NOT TRUE
      AND lower(ve.severity) NOT IN ('warning','info','advisory'))
    THEN 'Unresolved recorded integrity error' END,
   CASE WHEN EXISTS(SELECT 1 FROM public.results rr WHERE rr.sample_id=s.id AND rr.organization_id=c.organization_id AND rr.is_calculated)
     OR EXISTS(SELECT 1 FROM public.result_calculation_provenance cp JOIN public.results rr ON rr.calculation_provenance_id=cp.id
       AND rr.id=cp.result_id AND rr.organization_id=c.organization_id
       WHERE cp.organization_id=c.organization_id AND cp.input_snapshots @> jsonb_build_array(jsonb_build_object('result_id',r.id)))
    THEN 'Calculated dependent evidence requires controlled recalculation before approval' END,
   CASE WHEN s.sample_type NOT IN ('grab','composite') OR s.qc_parent_sample_id IS NOT NULL
     OR EXISTS(SELECT 1 FROM public.samples qs WHERE qs.organization_id=c.organization_id AND qs.project_id=s.project_id
       AND qs.status<>'cancelled' AND qs.qc_parent_sample_id=s.id)
     OR EXISTS(SELECT 1 FROM public.samples qs JOIN public.results qr ON qr.sample_id=qs.id AND qr.organization_id=c.organization_id
       WHERE qs.organization_id=c.organization_id AND qs.project_id=s.project_id AND qs.status<>'cancelled'
       AND qs.sample_type IN ('CS','FB','TB','EB','DUP','MS','MSD') AND qr.parameter_config_id=r.parameter_config_id
       AND (r.batch_id IS NULL OR qr.batch_id IS NULL OR qr.batch_id=r.batch_id))
    THEN 'Associated QC evidence requires recalculation or assessment before approval' END,
   CASE WHEN EXISTS(SELECT 1 FROM jsonb_array_elements(a.source_rows) v WHERE NOT EXISTS(
       SELECT 1 FROM public.analytical_amendment_candidates x WHERE x.request_id=a.id AND x.result_id=(v->>'result_id')::uuid
       AND x.organization_id=c.organization_id))
    THEN 'Other requested results still need correction candidates' END
   ]::text[],NULL)))
 FROM public.analytical_amendment_candidates c
 JOIN public.analytical_amendment_requests a ON a.id=c.request_id AND a.organization_id=c.organization_id AND a.project_id=c.project_id
 JOIN public.results r ON r.id=c.result_id AND r.organization_id=c.organization_id
 JOIN public.samples s ON s.id=r.sample_id AND s.organization_id=c.organization_id AND s.project_id=c.project_id
 JOIN public.projects p ON p.id=c.project_id AND p.organization_id=c.organization_id
 CROSS JOIN LATERAL public.analytical_amendment_latest(c.organization_id,c.project_id) latest
 WHERE c.request_id=_request AND c.result_id=_result AND c.revision=_revision
 AND c.revision=(SELECT max(y.revision) FROM public.analytical_amendment_candidates y WHERE y.request_id=c.request_id AND y.result_id=c.result_id)
 AND a.cancelled_at IS NULL AND a.completed_at IS NULL AND a.source_version=latest.version AND a.source_pdf_sha256=latest.pdf_sha256
 AND c.source_version=a.source_version AND c.source_pdf_sha256=a.source_pdf_sha256
 AND s.status='released' AND r.status='approved' AND r.is_calculated IS NOT TRUE AND p.status='completed'
$context$;

CREATE OR REPLACE FUNCTION public.guard_open_analytical_amendment_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $version$
BEGIN
 IF EXISTS(SELECT 1 FROM public.analytical_amendment_requests a WHERE a.project_id=NEW.project_id
  AND a.organization_id=NEW.organization_id AND a.cancelled_at IS NULL AND a.completed_at IS NULL) THEN
   RAISE EXCEPTION 'Resolve the open analytical correction before changing certificate scope' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$version$;

CREATE FUNCTION public.analytical_certificate_amendment_source(
 _actor uuid,_project_id uuid,_include_calculated boolean,_request_id uuid,_expected_version integer,
 _source_pdf_sha256 text,_reason text)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $source$
DECLARE lab uuid; issuer text; latest record; req public.analytical_amendment_requests%ROWTYPE;
 c public.analytical_amendment_candidates%ROWTYPE; qa public.analytical_amendment_events%ROWTYPE;
 st jsonb; source_row_value jsonb; revised_row jsonb; rows jsonb:='[]'::jsonb; outcome jsonb;
 normalized_reason text:=btrim(_reason);
BEGIN
 IF _expected_version IS NULL OR _expected_version NOT BETWEEN 1 AND 999 OR _source_pdf_sha256 IS NULL
 OR _source_pdf_sha256 !~ '^[a-f0-9]{64}$' OR normalized_reason IS NULL OR length(normalized_reason) NOT BETWEEN 1 AND 500
 OR _request_id IS NULL OR _include_calculated IS NULL THEN
  RAISE EXCEPTION 'Confirmed source version, hash and reason required' USING ERRCODE='22023'; END IF;
 SELECT p.organization_id,p.full_name INTO lab,issuer FROM public.profiles p
 WHERE p.id=_actor AND p.deactivated_at IS NULL AND nullif(btrim(p.full_name),'') IS NOT NULL
 AND EXISTS(SELECT 1 FROM public.user_roles u WHERE u.user_id=p.id AND u.organization_id=p.organization_id AND u.role='qa_officer');
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab AND p.status='completed')
 THEN RAISE EXCEPTION 'Named laboratory QA authorization required' USING ERRCODE='42501'; END IF;
 -- Check the existing authoritative original release route as well.
 PERFORM public.certificate_source(_actor,_project_id,_include_calculated);
 SELECT * INTO latest FROM public.analytical_amendment_latest(lab,_project_id);
 IF NOT FOUND OR latest.version IS DISTINCT FROM _expected_version OR latest.pdf_sha256 IS DISTINCT FROM _source_pdf_sha256
 OR latest.manifest->'include_calculated' IS DISTINCT FROM to_jsonb(_include_calculated) THEN
  RAISE EXCEPTION 'Issued source or scope changed' USING ERRCODE='40001'; END IF;
 SELECT * INTO req FROM public.analytical_amendment_requests a WHERE a.id=_request_id AND a.organization_id=lab
 AND a.project_id=_project_id AND a.source_version=_expected_version AND a.source_pdf_sha256=_source_pdf_sha256
 AND a.cancelled_at IS NULL AND a.completed_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Open correction request unavailable' USING ERRCODE='40001'; END IF;
 IF NOT public.analytical_amendment_ready(req.id) THEN RAISE EXCEPTION 'Every selected correction requires current independent approval' USING ERRCODE='23514'; END IF;
 FOR source_row_value IN SELECT v FROM jsonb_array_elements(latest.manifest->'results') v LOOP
  revised_row:=source_row_value;
  IF EXISTS(SELECT 1 FROM jsonb_array_elements(req.source_rows) v WHERE v->>'result_id'=source_row_value->>'result_id') THEN
   SELECT * INTO c FROM public.analytical_amendment_candidates x WHERE x.request_id=req.id
    AND x.result_id=(source_row_value->>'result_id')::uuid AND x.organization_id=lab ORDER BY revision DESC LIMIT 1;
   IF NOT FOUND OR c.original_row IS DISTINCT FROM source_row_value THEN RAISE EXCEPTION 'Candidate source changed' USING ERRCODE='40001'; END IF;
   st:=public.analytical_amendment_review_state(req.id,c.result_id,c.revision);
   IF st->>'stage' IS DISTINCT FROM 'approved' OR _actor=c.recorded_by OR _actor::text=st->>'reviewed_by'
   OR jsonb_array_length(st->'evidence'->'blockers')<>0
    OR EXISTS(SELECT 1 FROM public.results r WHERE r.id=c.result_id AND r.organization_id=lab
      AND (r.draft_handover_history @> jsonb_build_array(jsonb_build_object('from_actor',_actor::text))
        OR r.draft_handover_history @> jsonb_build_array(jsonb_build_object('from_actor',st->>'reviewed_by')))) THEN
    RAISE EXCEPTION 'Independent authorized correction evidence required' USING ERRCODE='42501'; END IF;
   SELECT * INTO qa FROM public.analytical_amendment_events e WHERE e.request_id=req.id AND e.result_id=c.result_id
     AND e.revision=c.revision AND e.event_no=(st->>'event_no')::integer AND e.action='approved' AND e.evidence_token=st->>'token';
   IF NOT FOUND OR qa.actor_id=c.recorded_by OR qa.actor_id::text=st->>'reviewed_by'
    OR EXISTS(SELECT 1 FROM public.results r WHERE r.id=c.result_id AND r.organization_id=lab
      AND r.draft_handover_history @> jsonb_build_array(jsonb_build_object('from_actor',qa.actor_id::text))) THEN
    RAISE EXCEPTION 'Independent approval unavailable' USING ERRCODE='23514'; END IF;
   revised_row:=source_row_value || jsonb_build_object(
     'analytical_value',source_row_value->'analytical_value' || c.proposed_value || jsonb_build_object(
       'canonical_value_text',c.proposed_value->>'canonical_value','entered_by',c.recorded_by,'entered_at',c.recorded_at,
       'reviewed_by',st->>'reviewed_by','reviewed_at',st->>'reviewed_at',
       'revision_number',coalesce((source_row_value->'analytical_value'->>'revision_number')::integer,0)+1),
     'approved_at',qa.recorded_at,'approver_name',qa.actor_name,
     'analytical_correction',jsonb_build_object('request_id',req.id,'candidate_revision',c.revision,'source_version',req.source_version,
       'source_pdf_sha256',req.source_pdf_sha256,'reason',c.reason,'approval_event',qa.event_no,'evidence_token',qa.evidence_token));
  END IF;
  rows:=rows||jsonb_build_array(revised_row);
 END LOOP;
 IF (SELECT count(*) FROM jsonb_array_elements(rows) v WHERE v->'analytical_correction'->>'request_id'=req.id::text)<>jsonb_array_length(req.source_rows)
 THEN RAISE EXCEPTION 'Missing corrected rows' USING ERRCODE='23514'; END IF;
 outcome:=latest.manifest || jsonb_build_object('version',_expected_version+1,'amends_version',_expected_version,
 'original_certificate_number',latest.manifest->>'certificate_number','amendment_kind','analytical',
 'analytical_amendment_request_id',req.id,'analytical_source_pdf_sha256',req.source_pdf_sha256,
 'amendment_reason',normalized_reason,'amendment_date',(statement_timestamp() AT TIME ZONE 'UTC')::date,
 'issuer_id',_actor,'issuer_name',issuer,'results',rows);
 IF octet_length(outcome::text)>5000000 THEN RAISE EXCEPTION 'Amended certificate source too large' USING ERRCODE='54000'; END IF;
 RETURN outcome::text;
END;
$source$;
REVOKE ALL ON FUNCTION public.analytical_certificate_amendment_source(uuid,uuid,boolean,uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.analytical_certificate_amendment_source(uuid,uuid,boolean,uuid,integer,text,text) TO service_role;

CREATE FUNCTION public.store_analytical_certificate_amendment(
 _actor uuid,_project_id uuid,_include_calculated boolean,_request_id uuid,_expected_version integer,
 _source_pdf_sha256 text,_reason text,_manifest text,_pdf_base64 text)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $store$
DECLARE source jsonb; pdf bytea; lab uuid;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Read committed required' USING ERRCODE='25001'; END IF;
 PERFORM 1 FROM public.projects p JOIN public.profiles pr ON pr.organization_id=p.organization_id
 WHERE p.id=_project_id AND pr.id=_actor FOR NO KEY UPDATE OF p;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory project unavailable' USING ERRCODE='42501'; END IF;
 source:=public.analytical_certificate_amendment_source(_actor,_project_id,_include_calculated,_request_id,_expected_version,_source_pdf_sha256,_reason)::jsonb;
 IF _manifest IS NULL OR source IS DISTINCT FROM _manifest::jsonb THEN RAISE EXCEPTION 'Correction evidence changed; regenerate' USING ERRCODE='40001'; END IF;
 IF _pdf_base64 IS NULL OR length(_pdf_base64)>14000000 THEN RAISE EXCEPTION 'Invalid certificate artifact size' USING ERRCODE='22023'; END IF;
 pdf:=decode(_pdf_base64,'base64');
 IF octet_length(pdf)<8 OR octet_length(pdf)>10000000 OR substring(pdf FROM 1 FOR 5)<>convert_to('%PDF-','UTF8')
 THEN RAISE EXCEPTION 'Invalid certificate PDF' USING ERRCODE='22023'; END IF;
 lab:=(source->>'organization_id')::uuid;
 -- Close the request in this transaction only. A failed insert or notice
 -- obligation rolls back completion, preserving the current certificate.
 UPDATE public.analytical_amendment_requests a SET completed_at=clock_timestamp(),completed_by=_actor,completed_version=_expected_version+1
 WHERE a.id=_request_id AND a.organization_id=lab AND a.project_id=_project_id AND a.cancelled_at IS NULL AND a.completed_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Open correction request unavailable' USING ERRCODE='40001'; END IF;
 INSERT INTO public.issued_certificate_amendments(project_id,organization_id,version,amends_version,issued_by,issuer_name,reason,manifest,pdf_bytes)
 VALUES(_project_id,lab,_expected_version+1,_expected_version,_actor,source->>'issuer_name',source->>'amendment_reason',source,pdf);
 INSERT INTO public.analytical_amendment_distribution(request_id,organization_id,project_id,version,source_pdf_sha256,amended_pdf_sha256)
 VALUES(_request_id,lab,_project_id,_expected_version+1,_source_pdf_sha256,encode(pg_catalog.sha256(pdf),'hex'));
 RETURN source->>'certificate_number';
END;
$store$;
REVOKE ALL ON FUNCTION public.store_analytical_certificate_amendment(uuid,uuid,boolean,uuid,integer,text,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.store_analytical_certificate_amendment(uuid,uuid,boolean,uuid,integer,text,text,text,text) TO service_role;
