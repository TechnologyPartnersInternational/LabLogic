-- #24 SMP-15: immutable, actor-bound cancellation of unreleased samples.
-- Cancellation is not deletion or release. Pending requests do not stop work;
-- any intervening change invalidates the exact requested scope.
CREATE TABLE public.sample_cancellation_requests (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 sample_id uuid NOT NULL REFERENCES public.samples(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 2000),
 evidence jsonb NOT NULL,
 requires_supervision boolean NOT NULL,
 requested_by uuid NOT NULL,
 requested_by_name text,
 requested_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX sample_cancellation_request_scope_idx ON public.sample_cancellation_requests(organization_id,sample_id,requested_at DESC,id);
CREATE TABLE public.sample_cancellation_authorizations (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 request_id uuid NOT NULL REFERENCES public.sample_cancellation_requests(id) ON DELETE RESTRICT,
 action text NOT NULL CHECK (action IN ('supervisor','cancelled','withdrawn')),
 config_ids uuid[] NOT NULL DEFAULT '{}',
 actor_id uuid NOT NULL,
 actor_name text,
 reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 2000),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(request_id,action,actor_id)
);
CREATE UNIQUE INDEX sample_cancellation_terminal_idx ON public.sample_cancellation_authorizations(request_id)
 WHERE action IN ('cancelled','withdrawn');
ALTER TABLE public.sample_cancellation_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sample_cancellation_authorizations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.sample_cancellation_requests,public.sample_cancellation_authorizations FROM PUBLIC,anon,authenticated,service_role;

-- Preserve a compact revision snapshot, not a second copy of analytical values.
CREATE FUNCTION public.sample_cancellation_evidence(_lab uuid,_sample uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT jsonb_build_object('sample_updated_at',s.updated_at,'sample_status',s.status,
 'started',s.status<>'received' OR EXISTS (
  SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab AND (
   public.result_assignment_has_evidence(to_jsonb(r))
   OR EXISTS(SELECT 1 FROM public.audit_logs a WHERE a.organization_id=_lab AND a.entity_type='results' AND a.entity_id=r.id
     AND (public.result_assignment_has_evidence(a.previous_value) OR public.result_assignment_has_evidence(a.new_value)))
   OR EXISTS(SELECT 1 FROM public.result_approval_snapshots a WHERE a.organization_id=_lab AND a.result_id=r.id)
   OR EXISTS(SELECT 1 FROM public.result_calculation_provenance c WHERE c.organization_id=_lab AND c.result_id=r.id)
   OR EXISTS(SELECT 1 FROM public.validation_errors v WHERE v.result_id=r.id))),
 'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.id,'config_id',r.parameter_config_id,
   'updated_at',r.updated_at,'revision',r.revision_number,'status',r.status) ORDER BY r.id)
   FROM public.results r WHERE r.sample_id=s.id AND r.organization_id=_lab),'[]'::jsonb))
 FROM public.samples s WHERE s.id=_sample AND s.organization_id=_lab
$$;
REVOKE ALL ON FUNCTION public.sample_cancellation_evidence(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.sample_cancellation_scope(_evidence jsonb)
RETURNS uuid[] LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT coalesce(array_agg(DISTINCT (r->>'config_id')::uuid ORDER BY (r->>'config_id')::uuid),'{}'::uuid[])
 FROM jsonb_array_elements(_evidence->'results') r
$$;
REVOKE ALL ON FUNCTION public.sample_cancellation_scope(jsonb) FROM PUBLIC,anon,authenticated,service_role;

-- Lock order matches analytical child writes and release. No live data migration.
CREATE FUNCTION public.lock_sample_cancellation_target(_lab uuid,_sample uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' AS $$
DECLARE project_id uuid;
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' THEN
  RAISE EXCEPTION 'Cancellation requires read committed isolation' USING ERRCODE='25001';
 END IF;
 SELECT s.project_id INTO project_id FROM public.samples s WHERE s.id=_sample AND s.organization_id=_lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample access required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.projects p WHERE p.id=project_id AND p.organization_id=_lab AND p.status='active'
  AND p.released_at IS NULL AND p.results_issued_date IS NULL FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Released or inactive samples require a different workflow' USING ERRCODE='23514'; END IF;
 PERFORM 1 FROM public.samples s WHERE s.id=_sample AND s.organization_id=_lab AND s.status NOT IN ('released','cancelled');
 IF NOT FOUND THEN RAISE EXCEPTION 'Active sample required' USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM public.samples s WHERE s.qc_parent_sample_id=_sample AND s.status<>'cancelled') THEN
  RAISE EXCEPTION 'Resolve linked active QC samples before cancelling their parent' USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM public.results r WHERE r.sample_id=_sample AND r.organization_id IS DISTINCT FROM _lab) THEN
  RAISE EXCEPTION 'Inconsistent analytical scope; cancellation refused' USING ERRCODE='23514'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.lock_sample_cancellation_target(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Terminal cancellations are retained even where all work is unstarted.
CREATE FUNCTION public.guard_sample_cancellation()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 IF TG_OP='DELETE' THEN
  IF auth.uid() IS NOT NULL OR OLD.status='cancelled' THEN
   RAISE EXCEPTION 'Use sample cancellation; records are retained' USING ERRCODE='42501';
  END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='UPDATE' AND OLD.status='cancelled' THEN
  RAISE EXCEPTION 'Cancelled sample records are immutable' USING ERRCODE='42501';
 END IF;
 IF NEW.qc_parent_sample_id IS NOT NULL AND EXISTS(SELECT 1 FROM public.samples s WHERE s.id=NEW.qc_parent_sample_id AND s.status='cancelled') THEN
  RAISE EXCEPTION 'A cancelled sample cannot be a new QC parent' USING ERRCODE='23514';
 END IF;
 IF NEW.status='cancelled' THEN
  IF TG_OP='INSERT' OR current_user NOT IN ('postgres','supabase_admin') OR NOT EXISTS(
   SELECT 1 FROM public.sample_cancellation_requests q
   JOIN public.sample_cancellation_authorizations a ON a.request_id=q.id AND a.organization_id=q.organization_id
   WHERE q.sample_id=NEW.id AND q.organization_id=NEW.organization_id AND a.action='cancelled') THEN
   RAISE EXCEPTION 'Use authorized cancellation workflow' USING ERRCODE='42501';
  END IF;
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_sample_cancellation() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zz_guard_sample_cancellation BEFORE INSERT OR UPDATE OR DELETE ON public.samples
 FOR EACH ROW EXECUTE FUNCTION public.guard_sample_cancellation();

CREATE FUNCTION public.guard_cancelled_result_write()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE sid uuid;
BEGIN
 sid:=CASE WHEN TG_OP='DELETE' THEN OLD.sample_id ELSE NEW.sample_id END;
 IF EXISTS(SELECT 1 FROM public.samples WHERE id=sid AND status='cancelled') THEN
  RAISE EXCEPTION 'Cancelled sample analytical records are immutable' USING ERRCODE='42501';
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_cancelled_result_write() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zz_guard_cancelled_result_write BEFORE INSERT OR UPDATE OR DELETE ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.guard_cancelled_result_write();

CREATE FUNCTION public.get_sample_cancellation_for_actor(_expected_actor uuid,_expected_lab uuid,_sample_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); s public.samples%ROWTYPE; q public.sample_cancellation_requests%ROWTYPE;
 history jsonb; approvals jsonb; ev jsonb; eligible uuid[]; scope uuid[]; covered boolean; terminal boolean; active boolean;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
  OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor') OR public.has_role(actor,'qa_officer'),false) THEN
  RAISE EXCEPTION 'Laboratory cancellation access required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO s FROM public.samples WHERE id=_sample_id AND organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample access required' USING ERRCODE='42501'; END IF;
 SELECT EXISTS(SELECT 1 FROM public.projects p WHERE p.id=s.project_id AND p.organization_id=lab AND p.status='active'
  AND p.results_issued_date IS NULL AND p.released_at IS NULL) AND s.status NOT IN ('released','cancelled')
 AND NOT EXISTS(SELECT 1 FROM public.samples c WHERE c.qc_parent_sample_id=s.id AND c.status<>'cancelled')
 AND NOT EXISTS(SELECT 1 FROM public.results r WHERE r.sample_id=s.id AND r.organization_id IS DISTINCT FROM lab) INTO active;
 ev:=public.sample_cancellation_evidence(lab,s.id);
 IF NOT (public.is_admin(actor) OR public.has_role(actor,'qa_officer')) AND cardinality(public.sample_cancellation_scope(ev))>0
  AND NOT EXISTS(SELECT 1 FROM unnest(public.sample_cancellation_scope(ev)) c WHERE public.result_department_role(c,true)) THEN
  RAISE EXCEPTION 'Assigned department scope required' USING ERRCODE='42501'; END IF;
 SELECT * INTO q FROM public.sample_cancellation_requests WHERE organization_id=lab AND sample_id=s.id
 ORDER BY requested_at DESC,id DESC LIMIT 1;
 scope:=public.sample_cancellation_scope(coalesce(q.evidence,ev));
 SELECT coalesce(array_agg(c),'{}'::uuid[]) INTO eligible FROM unnest(scope) c WHERE public.result_department_role(c,true);
 SELECT EXISTS(SELECT 1 FROM public.sample_cancellation_authorizations a WHERE a.request_id=q.id AND a.organization_id=lab AND a.action IN ('cancelled','withdrawn')) INTO terminal;
 SELECT EXISTS(SELECT 1 FROM public.sample_cancellation_authorizations a WHERE a.request_id=q.id AND a.organization_id=lab AND a.action='supervisor')
  AND NOT EXISTS(SELECT 1 FROM unnest(scope) c WHERE NOT EXISTS(SELECT 1 FROM public.sample_cancellation_authorizations a
    WHERE a.request_id=q.id AND a.organization_id=lab AND a.action='supervisor' AND c=ANY(a.config_ids))) INTO covered;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',a.id,'action',a.action,'actor_id',a.actor_id,'actor_name',a.actor_name,'reason',a.reason,'recorded_at',a.recorded_at,'config_count',cardinality(a.config_ids)) ORDER BY a.recorded_at,a.id),'[]'::jsonb)
 INTO approvals FROM public.sample_cancellation_authorizations a WHERE a.request_id=q.id AND a.organization_id=lab;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',h.id,'reason',h.reason,'requested_by',h.requested_by,'requested_by_name',h.requested_by_name,'requested_at',h.requested_at,'requires_supervision',h.requires_supervision,
 'authorizations',coalesce((SELECT jsonb_agg(jsonb_build_object('action',a.action,'actor_id',a.actor_id,'actor_name',a.actor_name,'reason',a.reason,'recorded_at',a.recorded_at,'config_count',cardinality(a.config_ids)) ORDER BY a.recorded_at,a.id) FROM public.sample_cancellation_authorizations a WHERE a.request_id=h.id AND a.organization_id=lab),'[]'::jsonb)) ORDER BY h.requested_at DESC,h.id DESC),'[]'::jsonb)
 INTO history FROM public.sample_cancellation_requests h WHERE h.organization_id=lab AND h.sample_id=s.id;
 RETURN jsonb_build_object('sample_id',s.id,'organization_id',lab,'sample_status',s.status,
 'started',coalesce((ev->>'started')::boolean,false),'evidence_token',md5(ev::text),'request_id',q.id,'request_reason',q.reason,
 'blocked_by_qc',EXISTS(SELECT 1 FROM public.samples c WHERE c.qc_parent_sample_id=s.id AND c.status<>'cancelled'),
 'stale',q.id IS NOT NULL AND NOT terminal AND q.evidence IS DISTINCT FROM ev,
 'history',history,'authorizations',approvals,'required_config_count',cardinality(scope),'eligible_config_count',cardinality(eligible),
 'can_request',active AND public.is_admin(actor) AND (q.id IS NULL OR terminal OR q.evidence IS DISTINCT FROM ev),
 'can_withdraw',active AND public.is_admin(actor) AND q.id IS NOT NULL AND NOT terminal,
 'can_supervise',active AND q.id IS NOT NULL AND q.requires_supervision AND NOT terminal AND q.evidence=ev
  AND public.has_role(actor,'lab_supervisor') AND (cardinality(scope)=0 OR cardinality(eligible)>0)
  AND NOT EXISTS(SELECT 1 FROM public.sample_cancellation_authorizations a WHERE a.request_id=q.id AND a.organization_id=lab AND a.action='supervisor' AND a.actor_id=actor),
 'can_finalize',active AND q.id IS NOT NULL AND q.requires_supervision AND NOT terminal AND q.evidence=ev AND covered
  AND public.has_role(actor,'qa_officer') AND NOT EXISTS(SELECT 1 FROM public.sample_cancellation_authorizations a
  WHERE a.request_id=q.id AND a.organization_id=lab AND a.action='supervisor' AND a.actor_id=actor));
END;
$$;
REVOKE ALL ON FUNCTION public.get_sample_cancellation_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_sample_cancellation_for_actor(uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION public.apply_sample_cancellation_for_actor(_expected_actor uuid,_expected_lab uuid,_sample_id uuid,
 _expected_request uuid,_expected_token text,_action text,_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); q public.sample_cancellation_requests%ROWTYPE; ev jsonb;
 snapshot jsonb; why text:=nullif(btrim(_reason),''); actor_name text; eligible uuid[]; saved uuid; affected integer;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
  OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'lab_supervisor') OR public.has_role(actor,'qa_officer'),false) THEN
  RAISE EXCEPTION 'Laboratory cancellation access required' USING ERRCODE='42501';
 END IF;
 IF _action IS NULL OR _action NOT IN ('request','supervisor','finalize','withdraw') OR why IS NULL OR length(why)>2000 THEN
  RAISE EXCEPTION 'Cancellation action and reason required' USING ERRCODE='22023';
 END IF;
 PERFORM public.lock_sample_cancellation_target(lab,_sample_id);
 SELECT * INTO q FROM public.sample_cancellation_requests WHERE organization_id=lab AND sample_id=_sample_id ORDER BY requested_at DESC,id DESC LIMIT 1;
 IF q.id IS DISTINCT FROM _expected_request THEN RAISE EXCEPTION 'Cancellation request changed; refresh' USING ERRCODE='PT409'; END IF;
 snapshot:=public.get_sample_cancellation_for_actor(actor,lab,_sample_id);
 ev:=public.sample_cancellation_evidence(lab,_sample_id);
 IF _expected_token IS DISTINCT FROM md5(ev::text) THEN RAISE EXCEPTION 'Sample evidence changed; refresh' USING ERRCODE='PT409'; END IF;
 SELECT nullif(btrim(full_name),'') INTO actor_name FROM public.profiles WHERE id=actor AND organization_id=lab;
 IF _action='request' THEN
  IF (snapshot->>'can_request')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'Cancellation request not authorized or already pending' USING ERRCODE='42501'; END IF;
  INSERT INTO public.sample_cancellation_requests(organization_id,sample_id,reason,evidence,requires_supervision,requested_by,requested_by_name)
   VALUES(lab,_sample_id,why,ev,(ev->>'started')::boolean,actor,actor_name) RETURNING * INTO q;
  saved:=q.id;
  IF NOT q.requires_supervision THEN
   INSERT INTO public.sample_cancellation_authorizations(organization_id,request_id,action,actor_id,actor_name,reason)
    VALUES(lab,q.id,'cancelled',actor,actor_name,why);
  ELSE RETURN saved; END IF;
 ELSIF _action='withdraw' THEN
  IF (snapshot->>'can_withdraw')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'Cancellation withdrawal not authorized' USING ERRCODE='42501'; END IF;
  INSERT INTO public.sample_cancellation_authorizations(organization_id,request_id,action,actor_id,actor_name,reason)
   VALUES(lab,q.id,'withdrawn',actor,actor_name,why);
  RETURN q.id;
 ELSIF _action='supervisor' THEN
  IF (snapshot->>'can_supervise')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'Current scoped supervisor authorization required' USING ERRCODE='42501'; END IF;
  SELECT coalesce(array_agg(c),'{}'::uuid[]) INTO eligible FROM unnest(public.sample_cancellation_scope(q.evidence)) c WHERE public.result_department_role(c,true);
  INSERT INTO public.sample_cancellation_authorizations(organization_id,request_id,action,config_ids,actor_id,actor_name,reason)
   VALUES(lab,q.id,'supervisor',eligible,actor,actor_name,why);
  RETURN q.id;
 ELSE
  IF (snapshot->>'can_finalize')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'Current complete supervisor coverage and independent QA authorization required' USING ERRCODE='42501'; END IF;
  INSERT INTO public.sample_cancellation_authorizations(organization_id,request_id,action,actor_id,actor_name,reason)
   VALUES(lab,q.id,'cancelled',actor,actor_name,why);
  saved:=q.id;
 END IF;
 UPDATE public.samples SET status='cancelled' WHERE id=_sample_id AND organization_id=lab AND status NOT IN ('cancelled','released');
 GET DIAGNOSTICS affected=ROW_COUNT;
 IF affected<>1 THEN RAISE EXCEPTION 'Cancellation target changed' USING ERRCODE='PT409'; END IF;
 RETURN saved;
END;
$$;
REVOKE ALL ON FUNCTION public.apply_sample_cancellation_for_actor(uuid,uuid,uuid,uuid,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.apply_sample_cancellation_for_actor(uuid,uuid,uuid,uuid,text,text,text) TO authenticated;
