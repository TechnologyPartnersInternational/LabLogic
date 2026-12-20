-- #24 SMP-14: physical custody is separate from analytical status.
-- Explicit, tenant-scoped retention policies and append-only sample events.
-- No automatic disposal, data deletion, historical backfill or universal retention period.
CREATE TABLE public.sample_custody_policies (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 matrix text NOT NULL,
 sample_type text NOT NULL,
 version integer NOT NULL CHECK (version>0),
 retention_days integer NOT NULL CHECK (retention_days BETWEEN 0 AND 36500),
 retention_anchor text NOT NULL CHECK (retention_anchor IN ('collection','release')),
 reason text NOT NULL CHECK (length(reason) BETWEEN 1 AND 2000),
 recorded_by uuid NOT NULL,
 recorded_by_name text,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(organization_id,matrix,sample_type,version)
);
CREATE TABLE public.sample_custody_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
 sample_id uuid NOT NULL REFERENCES public.samples(id) ON DELETE RESTRICT,
 sequence integer NOT NULL CHECK (sequence>0),
 event_kind text NOT NULL CHECK (event_kind IN ('stored','disposed')),
 policy_id uuid REFERENCES public.sample_custody_policies(id) ON DELETE RESTRICT,
 storage_location text NOT NULL CHECK (length(storage_location) BETWEEN 1 AND 500),
 container text NOT NULL CHECK (length(container) BETWEEN 1 AND 500),
 storage_conditions text NOT NULL CHECK (length(storage_conditions) BETWEEN 1 AND 1000),
 preservation text NOT NULL CHECK (length(preservation) BETWEEN 1 AND 1000),
 remaining_quantity numeric CHECK (remaining_quantity>=0 AND remaining_quantity<'Infinity'::numeric),
 quantity_unit text CHECK (quantity_unit IS NULL OR length(quantity_unit) BETWEEN 1 AND 100),
 retain_through date,
 disposal_method text,
 reason text NOT NULL CHECK (length(reason) BETWEEN 1 AND 2000),
 recorded_by uuid NOT NULL,
 recorded_by_name text,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(sample_id,sequence),
 CHECK ((remaining_quantity IS NULL)=(quantity_unit IS NULL)),
 CHECK ((event_kind='disposed' AND length(disposal_method) BETWEEN 1 AND 1000 AND disposal_method IS NOT NULL
    AND (remaining_quantity IS NULL OR remaining_quantity=0)) OR (event_kind='stored' AND disposal_method IS NULL))
);
ALTER TABLE public.sample_custody_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sample_custody_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.sample_custody_policies, public.sample_custody_events FROM PUBLIC,anon,authenticated,service_role;
-- All authenticated access goes through the actor-bound, tenant-checked RPCs.
-- Privileged offline database backup/restore remains possible.

CREATE FUNCTION public.sample_custody_snapshot(_lab uuid,_sample uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' AS $$
DECLARE s public.samples%ROWTYPE; p public.projects%ROWTYPE;
 policy public.sample_custody_policies%ROWTYPE; latest public.sample_custody_events%ROWTYPE;
 history jsonb; policies jsonb; retention_date date; historical_date date; explicit_date date;
BEGIN
 SELECT * INTO STRICT s FROM public.samples WHERE id=_sample AND organization_id=_lab;
 SELECT * INTO STRICT p FROM public.projects WHERE id=s.project_id AND organization_id=_lab;
 SELECT * INTO policy FROM public.sample_custody_policies
   WHERE organization_id=_lab AND matrix=s.matrix AND sample_type=s.sample_type
   ORDER BY version DESC LIMIT 1;
 SELECT coalesce(jsonb_agg(to_jsonb(v) ORDER BY v.version DESC),'[]'::jsonb) INTO policies
 FROM public.sample_custody_policies v WHERE v.organization_id=_lab AND v.matrix=s.matrix AND v.sample_type=s.sample_type;
 SELECT * INTO latest FROM public.sample_custody_events
   WHERE organization_id=_lab AND sample_id=_sample ORDER BY sequence DESC LIMIT 1;
 SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e.sequence DESC),'[]'::jsonb),max(e.retain_through)
 INTO history,explicit_date FROM public.sample_custody_events e
 WHERE e.organization_id=_lab AND e.sample_id=_sample;
 SELECT max((CASE WHEN v.retention_anchor='collection' THEN s.collection_date
             ELSE p.results_issued_date END)+v.retention_days)
 INTO historical_date FROM public.sample_custody_events e
 JOIN public.sample_custody_policies v ON v.id=e.policy_id AND v.organization_id=_lab
 WHERE e.organization_id=_lab AND e.sample_id=_sample;
 -- A new policy may extend, but cannot shorten, an already recorded minimum.
 retention_date:=greatest(explicit_date,historical_date,
   (CASE WHEN policy.retention_anchor='collection' THEN s.collection_date ELSE p.results_issued_date END)
    +policy.retention_days);
 RETURN jsonb_build_object('sample_id',s.id,'organization_id',_lab,
  'policy',CASE WHEN policy.id IS NULL THEN NULL ELSE to_jsonb(policy) END,
  'events',history,'policies',policies,'retain_through',retention_date,
  'can_dispose',coalesce(latest.event_kind='stored' AND policy.id IS NOT NULL
    AND s.status='released' AND p.released_at IS NOT NULL AND p.results_issued_date IS NOT NULL
    AND retention_date IS NOT NULL AND current_date>retention_date,false));
END;
$$;
REVOKE ALL ON FUNCTION public.sample_custody_snapshot(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.get_sample_custody_for_actor(_expected_actor uuid,_expected_lab uuid,_sample_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
    OR NOT coalesce(public.is_admin(actor) OR public.has_role(actor,'qa_officer'::public.lab_role),false)
    OR NOT EXISTS (SELECT 1 FROM public.samples WHERE id=_sample_id AND organization_id=lab) THEN
  RAISE EXCEPTION 'Authorized laboratory custody access required' USING ERRCODE='42501';
 END IF;
 RETURN public.sample_custody_snapshot(lab,_sample_id);
END;
$$;
REVOKE ALL ON FUNCTION public.get_sample_custody_for_actor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_sample_custody_for_actor(uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION public.set_sample_custody_policy_for_actor(_expected_actor uuid,_expected_lab uuid,_sample_id uuid,
 _expected_policy uuid,_retention_days integer,_retention_anchor text,_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); s public.samples%ROWTYPE;
 prior public.sample_custody_policies%ROWTYPE; saved uuid; actor_name text;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
    OR NOT coalesce(public.is_admin(actor),false) THEN
  RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
  RAISE EXCEPTION 'Custody update requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF _retention_days IS NULL OR _retention_days NOT BETWEEN 0 AND 36500
    OR _retention_anchor IS NULL OR _retention_anchor NOT IN ('collection','release')
    OR nullif(btrim(_reason),'') IS NULL OR length(btrim(_reason))>2000 THEN
  RAISE EXCEPTION 'Explicit retention days, anchor and reason required' USING ERRCODE='22023';
 END IF;
 PERFORM 1 FROM public.organizations WHERE id=lab FOR NO KEY UPDATE;
 SELECT * INTO s FROM public.samples WHERE id=_sample_id AND organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample access required' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM public.sample_custody_policies WHERE organization_id=lab
  AND matrix=s.matrix AND sample_type=s.sample_type ORDER BY version DESC LIMIT 1;
 IF prior.id IS DISTINCT FROM _expected_policy THEN
  RAISE EXCEPTION 'Retention policy changed; refresh' USING ERRCODE='PT409';
 END IF;
 IF prior.id IS NOT NULL AND prior.retention_days=_retention_days AND prior.retention_anchor=_retention_anchor THEN
  RAISE EXCEPTION 'Retention policy is unchanged' USING ERRCODE='22023';
 END IF;
 SELECT nullif(btrim(full_name),'') INTO actor_name FROM public.profiles WHERE id=actor AND organization_id=lab;
 INSERT INTO public.sample_custody_policies(organization_id,matrix,sample_type,version,retention_days,retention_anchor,reason,recorded_by,recorded_by_name)
 VALUES(lab,s.matrix,s.sample_type,coalesce(prior.version,0)+1,_retention_days,_retention_anchor,btrim(_reason),actor,actor_name)
 RETURNING id INTO saved;
 RETURN saved;
END;
$$;
REVOKE ALL ON FUNCTION public.set_sample_custody_policy_for_actor(uuid,uuid,uuid,uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.set_sample_custody_policy_for_actor(uuid,uuid,uuid,uuid,integer,text,text) TO authenticated;

CREATE FUNCTION public.record_sample_custody_for_actor(_expected_actor uuid,_expected_lab uuid,_sample_id uuid,
 _expected_event uuid,_expected_policy uuid,_details jsonb)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); s public.samples%ROWTYPE;
 p public.projects%ROWTYPE; prior public.sample_custody_events%ROWTYPE; policy public.sample_custody_policies%ROWTYPE;
 kind text; why text; qty numeric; unit text; keep_until date; saved uuid; actor_name text;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor OR lab IS DISTINCT FROM _expected_lab
    OR NOT coalesce(public.is_admin(actor),false) THEN
  RAISE EXCEPTION 'Laboratory administrator required' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
  RAISE EXCEPTION 'Custody update requires read committed isolation' USING ERRCODE='25001';
 END IF;
 IF jsonb_typeof(_details) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Custody details required' USING ERRCODE='22023'; END IF;
 kind:=_details->>'kind'; why:=nullif(btrim(_details->>'reason'),'');
 IF jsonb_typeof(_details->'reason') IS DISTINCT FROM 'string' OR kind IS NULL OR kind NOT IN ('stored','disposed') OR why IS NULL OR length(why)>2000 THEN
  RAISE EXCEPTION 'Custody action and reason required' USING ERRCODE='22023';
 END IF;
 -- Serialize against policy changes, project release and other custody writes.
 PERFORM 1 FROM public.organizations WHERE id=lab FOR NO KEY UPDATE;
 SELECT * INTO s FROM public.samples WHERE id=_sample_id AND organization_id=lab;
 IF NOT FOUND THEN RAISE EXCEPTION 'Laboratory sample access required' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT p FROM public.projects WHERE id=s.project_id AND organization_id=lab FOR NO KEY UPDATE;
 SELECT * INTO STRICT s FROM public.samples WHERE id=_sample_id AND organization_id=lab FOR KEY SHARE;
 SELECT * INTO prior FROM public.sample_custody_events WHERE sample_id=s.id AND organization_id=lab ORDER BY sequence DESC LIMIT 1;
 SELECT * INTO policy FROM public.sample_custody_policies WHERE organization_id=lab AND matrix=s.matrix
  AND sample_type=s.sample_type ORDER BY version DESC LIMIT 1;
 IF prior.id IS DISTINCT FROM _expected_event OR policy.id IS DISTINCT FROM _expected_policy THEN
  RAISE EXCEPTION 'Custody evidence or retention policy changed; refresh' USING ERRCODE='PT409';
 END IF;
 SELECT nullif(btrim(full_name),'') INTO actor_name FROM public.profiles WHERE id=actor AND organization_id=lab;
 IF prior.event_kind='disposed' THEN RAISE EXCEPTION 'Disposed sample custody is immutable' USING ERRCODE='23514'; END IF;
 IF kind='disposed' THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(_details) k WHERE k NOT IN ('kind','reason','disposal_method'))
   OR jsonb_typeof(_details->'disposal_method') IS DISTINCT FROM 'string'
   OR nullif(btrim(_details->>'disposal_method'),'') IS NULL OR length(btrim(_details->>'disposal_method'))>1000 THEN
   RAISE EXCEPTION 'Disposal method required; storage evidence cannot be changed' USING ERRCODE='22023';
  END IF;
  IF (public.sample_custody_snapshot(lab,s.id)->>'can_dispose')::boolean IS DISTINCT FROM true THEN
   RAISE EXCEPTION 'Disposal requires released sample, recorded storage and expired configured retention' USING ERRCODE='23514';
  END IF;
  INSERT INTO public.sample_custody_events(organization_id,sample_id,sequence,event_kind,policy_id,storage_location,
   container,storage_conditions,preservation,remaining_quantity,quantity_unit,retain_through,disposal_method,reason,recorded_by,recorded_by_name)
  VALUES(lab,s.id,prior.sequence+1,kind,policy.id,prior.storage_location,prior.container,prior.storage_conditions,
   prior.preservation,CASE WHEN prior.remaining_quantity IS NOT NULL THEN 0 ELSE NULL END,prior.quantity_unit,
   prior.retain_through,btrim(_details->>'disposal_method'),why,actor,actor_name) RETURNING id INTO saved;
 ELSE
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(_details) k WHERE k NOT IN
     ('kind','reason','storage_location','container','storage_conditions','preservation','remaining_quantity','quantity_unit','retain_through'))
   OR EXISTS(SELECT 1 FROM unnest(ARRAY['storage_location','container','storage_conditions','preservation']) f
      WHERE jsonb_typeof(_details->f) IS DISTINCT FROM 'string' OR nullif(btrim(_details->>f),'') IS NULL) THEN
   RAISE EXCEPTION 'Storage location, container, conditions and preservation required' USING ERRCODE='22023';
  END IF;
  IF nullif(_details->>'remaining_quantity','') IS NOT NULL THEN
   IF jsonb_typeof(_details->'remaining_quantity') IS DISTINCT FROM 'number' THEN
    RAISE EXCEPTION 'Remaining quantity must be numeric' USING ERRCODE='22023'; END IF;
   qty:=(_details->>'remaining_quantity')::numeric;
  END IF;
  IF jsonb_typeof(_details->'quantity_unit') NOT IN ('string','null') OR jsonb_typeof(_details->'retain_through') NOT IN ('string','null') THEN
   RAISE EXCEPTION 'Quantity unit and retention date must be text' USING ERRCODE='22023'; END IF;
  unit:=nullif(btrim(_details->>'quantity_unit'),'');
  IF (qty IS NULL)<>(unit IS NULL) OR qty<0 OR qty>='Infinity'::numeric THEN
   RAISE EXCEPTION 'Nonnegative quantity and unit must be paired' USING ERRCODE='22023'; END IF;
  IF nullif(_details->>'retain_through','') IS NOT NULL THEN
   IF (_details->>'retain_through') !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Use an ISO retention date' USING ERRCODE='22023'; END IF;
   keep_until:=(_details->>'retain_through')::date;
   IF keep_until<s.collection_date THEN RAISE EXCEPTION 'Retention cannot precede collection' USING ERRCODE='22023'; END IF;
  END IF;
  INSERT INTO public.sample_custody_events(organization_id,sample_id,sequence,event_kind,policy_id,storage_location,
   container,storage_conditions,preservation,remaining_quantity,quantity_unit,retain_through,reason,recorded_by,recorded_by_name)
  VALUES(lab,s.id,coalesce(prior.sequence,0)+1,kind,policy.id,btrim(_details->>'storage_location'),
   btrim(_details->>'container'),btrim(_details->>'storage_conditions'),btrim(_details->>'preservation'),
   qty,unit,keep_until,why,actor,actor_name) RETURNING id INTO saved;
 END IF;
 RETURN saved;
END;
$$;
REVOKE ALL ON FUNCTION public.record_sample_custody_for_actor(uuid,uuid,uuid,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.record_sample_custody_for_actor(uuid,uuid,uuid,uuid,uuid,jsonb) TO authenticated;
