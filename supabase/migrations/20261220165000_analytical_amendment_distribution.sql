-- #15 REP-06: prior-recipient reconciliation and immutable evidence of
-- externally dispatched amended certificates. No recipient is invented from
-- a current client email; no record claims provider delivery confirmation.
CREATE TABLE public.analytical_amendment_recipient_sets (
 request_id uuid PRIMARY KEY REFERENCES public.analytical_amendment_distribution(request_id) ON DELETE RESTRICT,
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 reconciliation_reference text NOT NULL CHECK(length(btrim(reconciliation_reference)) BETWEEN 1 AND 1000),
 recipient_count integer NOT NULL CHECK(recipient_count BETWEEN 0 AND 100),
 recorded_by uuid NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE public.analytical_amendment_recipients (
 request_id uuid NOT NULL REFERENCES public.analytical_amendment_recipient_sets(request_id) ON DELETE RESTRICT,
 recipient_no integer NOT NULL CHECK(recipient_no BETWEEN 1 AND 100),
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 recipient text NOT NULL CHECK(length(btrim(recipient)) BETWEEN 1 AND 254),
 channel text NOT NULL CHECK(channel IN ('email','secure_portal')),
 original_dispatch_reference text NOT NULL CHECK(length(btrim(original_dispatch_reference)) BETWEEN 1 AND 1000),
 PRIMARY KEY(request_id,recipient_no), UNIQUE(request_id,channel,recipient)
);
CREATE TABLE public.analytical_amendment_notice_evidence (
 request_id uuid NOT NULL,
 recipient_no integer NOT NULL,
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 dispatch_reference text NOT NULL CHECK(length(btrim(dispatch_reference)) BETWEEN 1 AND 1000),
 dispatched_at timestamptz NOT NULL,
 recorded_by uuid NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(request_id,recipient_no),
 FOREIGN KEY(request_id,recipient_no) REFERENCES public.analytical_amendment_recipients(request_id,recipient_no) ON DELETE RESTRICT
);
ALTER TABLE public.analytical_amendment_recipient_sets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.analytical_amendment_recipients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.analytical_amendment_notice_evidence ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.analytical_amendment_recipient_sets,public.analytical_amendment_recipients,public.analytical_amendment_notice_evidence FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_analytical_recipient_set BEFORE UPDATE OR DELETE ON public.analytical_amendment_recipient_sets FOR EACH ROW EXECUTE FUNCTION public.guard_analytical_amendment_candidate();
CREATE TRIGGER guard_analytical_recipient BEFORE UPDATE OR DELETE ON public.analytical_amendment_recipients FOR EACH ROW EXECUTE FUNCTION public.guard_analytical_amendment_candidate();
CREATE TRIGGER guard_analytical_notice BEFORE UPDATE OR DELETE ON public.analytical_amendment_notice_evidence FOR EACH ROW EXECUTE FUNCTION public.guard_analytical_amendment_candidate();

CREATE FUNCTION public.analytical_amendment_distribution_pending(_request uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $pending$
 SELECT EXISTS(SELECT 1 FROM public.analytical_amendment_distribution d WHERE d.request_id=_request AND
  (NOT EXISTS(SELECT 1 FROM public.analytical_amendment_recipient_sets s WHERE s.request_id=d.request_id AND s.organization_id=d.organization_id)
   OR EXISTS(SELECT 1 FROM public.analytical_amendment_recipients r WHERE r.request_id=d.request_id AND r.organization_id=d.organization_id
     AND NOT EXISTS(SELECT 1 FROM public.analytical_amendment_notice_evidence n WHERE n.request_id=r.request_id AND n.recipient_no=r.recipient_no AND n.organization_id=d.organization_id))))
$pending$;
REVOKE ALL ON FUNCTION public.analytical_amendment_distribution_pending(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.get_analytical_amendment_distribution_for_actor(_expected_actor uuid,_expected_lab uuid,_project_id uuid,_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $read$
DECLARE lab uuid; d public.analytical_amendment_distribution%ROWTYPE; answer jsonb;
BEGIN
 lab:=public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 SELECT * INTO d FROM public.analytical_amendment_distribution x WHERE x.request_id=_request_id AND x.organization_id=lab AND x.project_id=_project_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Issued correction distribution unavailable' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('actor_id',auth.uid(),'organization_id',lab,'project_id',_project_id,'request_id',d.request_id,
 'version',d.version,'source_pdf_sha256',d.source_pdf_sha256,'amended_pdf_sha256',d.amended_pdf_sha256,
 'issued_at',d.recorded_at,'pending',public.analytical_amendment_distribution_pending(d.request_id),
 'reconciliation',(SELECT to_jsonb(s) FROM public.analytical_amendment_recipient_sets s WHERE s.request_id=d.request_id AND s.organization_id=lab),
 'recipients',coalesce((SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object('notice',to_jsonb(n)) ORDER BY r.recipient_no)
  FROM public.analytical_amendment_recipients r LEFT JOIN public.analytical_amendment_notice_evidence n
  ON n.request_id=r.request_id AND n.recipient_no=r.recipient_no AND n.organization_id=lab
  WHERE r.request_id=d.request_id AND r.organization_id=lab),'[]'::jsonb)) INTO answer;
 IF octet_length(answer::text)>1000000 THEN RAISE EXCEPTION 'Distribution register too large' USING ERRCODE='54000'; END IF;
 RETURN answer;
END;
$read$;
REVOKE ALL ON FUNCTION public.get_analytical_amendment_distribution_for_actor(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_analytical_amendment_distribution_for_actor(uuid,uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION public.record_analytical_amendment_recipient_set_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_request_id uuid,_version integer,
 _source_hash text,_amended_hash text,_reference text,_recipients jsonb,_confirmed boolean)
RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $recipients$
DECLARE lab uuid; d public.analytical_amendment_distribution%ROWTYPE; row_value jsonb;
 recipient_no integer:=0; channel text; recipient text; dispatch_reference text; ref text:=btrim(_reference);
BEGIN
 lab:=public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Read committed required' USING ERRCODE='25001'; END IF;
 IF _confirmed IS DISTINCT FROM true OR ref IS NULL OR length(ref) NOT BETWEEN 1 AND 1000
 OR _recipients IS NULL OR jsonb_typeof(_recipients)<>'array' OR octet_length(_recipients::text)>200000
 THEN RAISE EXCEPTION 'Explicit reconciliation of actual prior dispatch records required' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(_recipients)>100 THEN RAISE EXCEPTION 'Recipient set too large' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
 PERFORM public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 SELECT * INTO d FROM public.analytical_amendment_distribution x WHERE x.request_id=_request_id AND x.organization_id=lab AND x.project_id=_project_id;
 IF NOT FOUND OR d.version IS DISTINCT FROM _version OR d.source_pdf_sha256 IS DISTINCT FROM _source_hash OR d.amended_pdf_sha256 IS DISTINCT FROM _amended_hash
 THEN RAISE EXCEPTION 'Exact issued version and both fingerprints required' USING ERRCODE='40001'; END IF;
 INSERT INTO public.analytical_amendment_recipient_sets(request_id,organization_id,reconciliation_reference,recipient_count,recorded_by)
 VALUES(d.request_id,lab,ref,jsonb_array_length(_recipients),auth.uid());
 FOR row_value IN SELECT v FROM jsonb_array_elements(_recipients) v LOOP
  recipient_no:=recipient_no+1;
  IF jsonb_typeof(row_value)<>'object' OR jsonb_typeof(row_value->'recipient') IS DISTINCT FROM 'string'
   OR jsonb_typeof(row_value->'channel') IS DISTINCT FROM 'string' OR jsonb_typeof(row_value->'reference') IS DISTINCT FROM 'string'
  THEN RAISE EXCEPTION 'Recipient, channel and original dispatch reference required' USING ERRCODE='22023'; END IF;
  channel:=row_value->>'channel'; recipient:=btrim(row_value->>'recipient'); dispatch_reference:=btrim(row_value->>'reference');
  IF channel NOT IN ('email','secure_portal') OR length(recipient) NOT BETWEEN 1 AND 254 OR recipient ~ '[[:cntrl:]]'
   OR length(dispatch_reference) NOT BETWEEN 1 AND 1000
   OR (channel='email' AND recipient !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$')
  THEN RAISE EXCEPTION 'Valid prior recipient and dispatch reference required' USING ERRCODE='22023'; END IF;
  IF channel='email' THEN recipient:=lower(recipient); END IF;
  INSERT INTO public.analytical_amendment_recipients(request_id,recipient_no,organization_id,recipient,channel,original_dispatch_reference)
  VALUES(d.request_id,recipient_no,lab,recipient,channel,dispatch_reference);
 END LOOP;
 RETURN recipient_no;
END;
$recipients$;
REVOKE ALL ON FUNCTION public.record_analytical_amendment_recipient_set_for_actor(uuid,uuid,uuid,uuid,integer,text,text,text,jsonb,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.record_analytical_amendment_recipient_set_for_actor(uuid,uuid,uuid,uuid,integer,text,text,text,jsonb,boolean) TO authenticated;

CREATE FUNCTION public.record_analytical_amendment_notice_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_request_id uuid,_version integer,
 _amended_hash text,_recipient_no integer,_dispatch_reference text,_dispatched_at timestamptz,_confirmed boolean)
RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $notice$
DECLARE lab uuid; d public.analytical_amendment_distribution%ROWTYPE; ref text:=btrim(_dispatch_reference);
BEGIN
 lab:=public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'Read committed required' USING ERRCODE='25001'; END IF;
 IF _confirmed IS DISTINCT FROM true OR ref IS NULL OR length(ref) NOT BETWEEN 1 AND 1000 OR _recipient_no IS NULL
 OR _dispatched_at IS NULL OR NOT isfinite(_dispatched_at) OR _dispatched_at>clock_timestamp()
 THEN RAISE EXCEPTION 'Actual dispatch reference, time and explicit confirmation required' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=_project_id AND p.organization_id=lab FOR NO KEY UPDATE;
 PERFORM public.analytical_amendment_qa_scope(_expected_actor,_expected_lab,_project_id);
 SELECT * INTO d FROM public.analytical_amendment_distribution x WHERE x.request_id=_request_id AND x.organization_id=lab AND x.project_id=_project_id;
 IF NOT FOUND OR d.version IS DISTINCT FROM _version OR d.amended_pdf_sha256 IS DISTINCT FROM _amended_hash
 THEN RAISE EXCEPTION 'Exact amended artifact required' USING ERRCODE='40001'; END IF;
 IF _dispatched_at<d.recorded_at OR NOT EXISTS(SELECT 1 FROM public.analytical_amendment_recipients r WHERE r.request_id=d.request_id AND r.recipient_no=_recipient_no AND r.organization_id=lab)
 THEN RAISE EXCEPTION 'Recorded prior recipient and post-issuance dispatch required' USING ERRCODE='23514'; END IF;
 INSERT INTO public.analytical_amendment_notice_evidence(request_id,recipient_no,organization_id,dispatch_reference,dispatched_at,recorded_by)
 VALUES(d.request_id,_recipient_no,lab,ref,_dispatched_at,auth.uid());
 RETURN _recipient_no;
END;
$notice$;
REVOKE ALL ON FUNCTION public.record_analytical_amendment_notice_for_actor(uuid,uuid,uuid,uuid,integer,text,integer,text,timestamptz,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.record_analytical_amendment_notice_for_actor(uuid,uuid,uuid,uuid,integer,text,integer,text,timestamptz,boolean) TO authenticated;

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
 'recipient_reconciliation_required',public.analytical_amendment_distribution_pending(a.id))
 ORDER BY a.requested_at DESC,a.id) FROM public.analytical_amendment_requests a WHERE a.organization_id=lab AND a.project_id=_project_id),'[]'::jsonb))
 INTO answer;
 IF octet_length(answer::text)>5000000 THEN RAISE EXCEPTION 'Amendment register too large' USING ERRCODE='54000'; END IF;
 RETURN answer;
END;
$$;

