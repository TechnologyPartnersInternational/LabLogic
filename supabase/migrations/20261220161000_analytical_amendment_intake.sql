-- #15 REP-06: controlled post-issuance analytical amendment intake.
-- No released value, original certificate, or previously approved evidence is modified.
-- A request is not an approval, an amendment, or a client notification.
CREATE TABLE public.analytical_amendment_requests (
 id uuid PRIMARY KEY,
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 project_id uuid NOT NULL REFERENCES public.issued_certificates(project_id) ON DELETE RESTRICT,
 source_version integer NOT NULL CHECK(source_version BETWEEN 1 AND 999),
 source_pdf_sha256 text NOT NULL CHECK(source_pdf_sha256 ~ '^[a-f0-9]{64}$'),
 source_rows jsonb NOT NULL CHECK(jsonb_typeof(source_rows)='array' AND jsonb_array_length(source_rows) BETWEEN 1 AND 500),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 2000),
 requested_by uuid NOT NULL,
 requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 cancelled_by uuid,
 cancelled_at timestamptz,
 cancellation_reason text,
 CHECK((cancelled_at IS NULL AND cancelled_by IS NULL AND cancellation_reason IS NULL) OR
       (cancelled_at IS NOT NULL AND cancelled_by IS NOT NULL AND cancellation_reason IS NOT NULL AND length(btrim(cancellation_reason)) BETWEEN 1 AND 2000))
);
CREATE UNIQUE INDEX analytical_amendment_one_open_per_project ON public.analytical_amendment_requests(project_id) WHERE cancelled_at IS NULL;
ALTER TABLE public.analytical_amendment_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.analytical_amendment_requests FROM PUBLIC,anon,authenticated,service_role;

-- A narrowly scoped internal helper; never executable from browser/service.
CREATE FUNCTION public.analytical_amendment_latest(_lab uuid,_project uuid)
RETURNS TABLE(version integer,pdf_sha256 text,manifest jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT x.version,encode(pg_catalog.sha256(x.pdf_bytes),'hex'),x.manifest
 FROM (
  SELECT 1 AS version,c.pdf_bytes,c.manifest FROM public.issued_certificates c
   WHERE c.organization_id=_lab AND c.project_id=_project
  UNION ALL
  SELECT a.version,a.pdf_bytes,a.manifest FROM public.issued_certificate_amendments a
   WHERE a.organization_id=_lab AND a.project_id=_project
 ) x ORDER BY x.version DESC LIMIT 1
$$;
REVOKE ALL ON FUNCTION public.analytical_amendment_latest(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.analytical_amendment_qa_scope(_expected_actor uuid,_expected_lab uuid,_project_id uuid)
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
 OR NOT EXISTS(SELECT 1 FROM public.profiles p JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=p.organization_id
 WHERE p.id=actor AND p.organization_id=lab AND p.deactivated_at IS NULL AND nullif(btrim(p.full_name),'') IS NOT NULL AND u.role='qa_officer')
 OR NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab AND p.status='completed'
 AND (p.released_at IS NOT NULL OR p.results_issued_date IS NOT NULL)) THEN
   RAISE EXCEPTION 'Authorized named laboratory QA officer required' USING ERRCODE='42501';
 END IF;
 RETURN lab;
END;
$$;
REVOKE ALL ON FUNCTION public.analytical_amendment_qa_scope(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.get_analytical_amendment_register_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE lab uuid; latest record; answer jsonb;
BEGIN
 lab:=public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 SELECT * INTO latest FROM public.analytical_amendment_latest(lab,_project_id);
 IF NOT FOUND THEN RAISE EXCEPTION 'Issued certificate required' USING ERRCODE='23514'; END IF;
 SELECT jsonb_build_object('actor_id',auth.uid(),'organization_id',lab,'project_id',_project_id,
 'version',latest.version,'pdf_sha256',latest.pdf_sha256,
 'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',v->>'result_id','sample',v->>'sample_id',
 'parameter',v->'metadata'->>'parameter_name','value',v->'analytical_value'->>'entered_value',
 'unit',v->'analytical_value'->>'entered_unit','calculated',v->'analytical_value'->'is_calculated') ORDER BY v->>'sample_id',v->>'result_id')
 FROM jsonb_array_elements(latest.manifest->'results') v),'[]'::jsonb),
 'requests',coalesce((SELECT jsonb_agg(jsonb_build_object('id',a.id,'source_version',a.source_version,
 'source_pdf_sha256',a.source_pdf_sha256,'reason',a.reason,'requested_by',a.requested_by,'requested_at',a.requested_at,
 'result_ids',(SELECT jsonb_agg(v->>'result_id' ORDER BY v->>'result_id') FROM jsonb_array_elements(a.source_rows) v),
 'cancelled_by',a.cancelled_by,'cancelled_at',a.cancelled_at,'cancellation_reason',a.cancellation_reason)
 ORDER BY a.requested_at DESC,a.id) FROM public.analytical_amendment_requests a WHERE a.organization_id=lab AND a.project_id=_project_id),'[]'::jsonb))
 INTO answer;
 IF octet_length(answer::text)>5000000 THEN RAISE EXCEPTION 'Amendment register too large' USING ERRCODE='54000'; END IF;
 RETURN answer;
END;
$$;
REVOKE ALL ON FUNCTION public.get_analytical_amendment_register_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_analytical_amendment_register_for_actor(uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION public.request_analytical_amendment_for_actor(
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
 AND a.source_pdf_sha256=_source_pdf_sha256 AND a.source_rows=selected AND a.reason=why AND a.cancelled_at IS NULL) THEN
  RETURN _request_id;
 END IF;
 IF EXISTS(SELECT 1 FROM public.analytical_amendment_requests a WHERE a.project_id=_project_id AND a.cancelled_at IS NULL) THEN
  RAISE EXCEPTION 'A correction request is already open; review it before creating another' USING ERRCODE='23505';
 END IF;
 INSERT INTO public.analytical_amendment_requests(id,organization_id,project_id,source_version,source_pdf_sha256,source_rows,reason,requested_by)
 VALUES(_request_id,lab,_project_id,_source_version,_source_pdf_sha256,selected,why,auth.uid());
 RETURN _request_id;
END;
$$;
REVOKE ALL ON FUNCTION public.request_analytical_amendment_for_actor(uuid,uuid,uuid,uuid,integer,text,uuid[],text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.request_analytical_amendment_for_actor(uuid,uuid,uuid,uuid,integer,text,uuid[],text) TO authenticated;

CREATE FUNCTION public.cancel_analytical_amendment_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_request_id uuid,_reason text)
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
 WHERE id=_request_id AND organization_id=lab AND project_id=_project_id AND cancelled_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Open correction request unavailable' USING ERRCODE='40001'; END IF;
 RETURN _request_id;
END;
$$;
REVOKE ALL ON FUNCTION public.cancel_analytical_amendment_for_actor(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.cancel_analytical_amendment_for_actor(uuid,uuid,uuid,uuid,text) TO authenticated;
