-- Replay the immutable published history before changing reporting scope. Original
-- approval snapshots remain authoritative for uncorrected and calculated rows.
-- Only an issued, completed correction with its exact prior row and approval
-- evidence may replace a measured row. Do not re-evaluate historical approval
-- against today's mutable laboratory settings or resurrect the old value.
CREATE FUNCTION public.certificate_scope_replay_rows(_lab uuid,_project uuid,_base jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $replay$
DECLARE original public.issued_certificates%ROWTYPE; a public.issued_certificate_amendments%ROWTYPE;
 req public.analytical_amendment_requests%ROWTYPE; c public.analytical_amendment_candidates%ROWTYPE;
 qa public.analytical_amendment_events%ROWTYPE; review public.analytical_amendment_events%ROWTYPE;
 rows_by_id jsonb; oldrow jsonb; newrow jsonb; expected_row jsonb; marker jsonb; expected jsonb; actual jsonb;
 previous_version integer:=1; previous_hash text; previous_scope boolean; current_scope boolean; kind text;
BEGIN
 SELECT * INTO original FROM public.issued_certificates i WHERE i.organization_id=_lab AND i.project_id=_project;
 IF NOT FOUND OR jsonb_typeof(_base) IS DISTINCT FROM 'array' OR jsonb_typeof(original.manifest->'include_calculated') IS DISTINCT FROM 'boolean' THEN
  RAISE EXCEPTION 'Original certificate evidence unavailable' USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(_base) v WHERE nullif(v->>'result_id','') IS NULL
    OR v->'analytical_value'->>'is_calculated' NOT IN ('true','false')
    OR v->'analytical_value'->>'is_calculated' IS NULL)
 OR (SELECT count(DISTINCT v->>'result_id') FROM jsonb_array_elements(_base) v)<>jsonb_array_length(_base) THEN
  RAISE EXCEPTION 'Invalid released result identities' USING ERRCODE='23514'; END IF;
 SELECT coalesce(jsonb_object_agg(v->>'result_id',v),'{}'::jsonb) INTO rows_by_id FROM jsonb_array_elements(_base) v;
 previous_scope:=(original.manifest->>'include_calculated')::boolean;
 previous_hash:=encode(pg_catalog.sha256(original.pdf_bytes),'hex');
 SELECT coalesce(jsonb_agg(v ORDER BY v->>'result_id'),'[]'::jsonb) INTO expected FROM jsonb_array_elements(_base) v
  WHERE previous_scope OR v->'analytical_value'->>'is_calculated'='false';
 SELECT coalesce(jsonb_agg(v ORDER BY v->>'result_id'),'[]'::jsonb) INTO actual FROM jsonb_array_elements(original.manifest->'results') v;
 IF actual IS DISTINCT FROM expected THEN
  RAISE EXCEPTION 'Released analytical evidence differs from original issued record' USING ERRCODE='23514'; END IF;
 FOR a IN SELECT * FROM public.issued_certificate_amendments i WHERE i.organization_id=_lab AND i.project_id=_project ORDER BY i.version LOOP
  IF a.version<>previous_version+1 OR a.amends_version<>previous_version
    OR jsonb_typeof(a.manifest->'include_calculated') IS DISTINCT FROM 'boolean'
    OR a.manifest->>'release_date' IS DISTINCT FROM original.manifest->>'release_date' THEN
   RAISE EXCEPTION 'Invalid issued certificate history' USING ERRCODE='23514'; END IF;
  current_scope:=(a.manifest->>'include_calculated')::boolean;
  kind:=coalesce(a.manifest->>'amendment_kind','scope');
  IF kind='analytical' THEN
   SELECT * INTO req FROM public.analytical_amendment_requests r
    WHERE r.organization_id=_lab AND r.project_id=_project AND r.id::text=a.manifest->>'analytical_amendment_request_id'
    AND r.completed_version=a.version AND r.completed_at IS NOT NULL AND r.cancelled_at IS NULL
    AND r.completed_by=a.issued_by AND r.source_version=previous_version AND r.source_pdf_sha256=previous_hash;
   IF NOT FOUND OR current_scope IS DISTINCT FROM previous_scope
    OR a.manifest->>'analytical_source_pdf_sha256' IS DISTINCT FROM previous_hash THEN
    RAISE EXCEPTION 'Analytical correction history is not bound to prior issued artifact' USING ERRCODE='23514'; END IF;
   FOR oldrow IN SELECT v FROM jsonb_array_elements(req.source_rows) v LOOP
    IF rows_by_id->(oldrow->>'result_id') IS DISTINCT FROM oldrow
     OR oldrow->'analytical_value'->>'is_calculated' IS DISTINCT FROM 'false' THEN
     RAISE EXCEPTION 'Analytical correction source row differs from issued history' USING ERRCODE='23514'; END IF;
    SELECT v INTO newrow FROM jsonb_array_elements(a.manifest->'results') v WHERE v->>'result_id'=oldrow->>'result_id';
    marker:=newrow->'analytical_correction';
    IF NOT FOUND OR marker->>'request_id' IS DISTINCT FROM req.id::text
     OR marker->>'source_version' IS DISTINCT FROM req.source_version::text
     OR marker->>'source_pdf_sha256' IS DISTINCT FROM previous_hash THEN
     RAISE EXCEPTION 'Corrected result missing from issued history' USING ERRCODE='23514'; END IF;
    SELECT * INTO c FROM public.analytical_amendment_candidates x WHERE x.organization_id=_lab AND x.project_id=_project
     AND x.request_id=req.id AND x.result_id::text=oldrow->>'result_id' AND x.revision::text=marker->>'candidate_revision'
     AND x.original_row=oldrow AND x.source_version=previous_version AND x.source_pdf_sha256=previous_hash;
    IF NOT FOUND OR marker->>'reason' IS DISTINCT FROM c.reason THEN
     RAISE EXCEPTION 'Immutable correction candidate unavailable' USING ERRCODE='23514'; END IF;
    SELECT * INTO qa FROM public.analytical_amendment_events e WHERE e.organization_id=_lab AND e.request_id=req.id
     AND e.result_id=c.result_id AND e.revision=c.revision AND e.event_no::text=marker->>'approval_event'
     AND e.action='approved' AND e.evidence_token=marker->>'evidence_token';
    IF NOT FOUND OR qa.actor_id=c.recorded_by THEN
     RAISE EXCEPTION 'Independent correction approval unavailable' USING ERRCODE='23514'; END IF;
    SELECT * INTO review FROM public.analytical_amendment_events e WHERE e.organization_id=_lab AND e.request_id=req.id
     AND e.result_id=c.result_id AND e.revision=c.revision AND e.action='reviewed'
     AND e.evidence_token=qa.evidence_token AND e.event_no<qa.event_no ORDER BY e.event_no DESC LIMIT 1;
    IF NOT FOUND OR review.actor_id IN (c.recorded_by,qa.actor_id)
     OR (newrow->'analytical_value'->>'entered_at')::timestamptz IS DISTINCT FROM c.recorded_at
     OR (newrow->'analytical_value'->>'reviewed_at')::timestamptz IS DISTINCT FROM review.recorded_at
     OR (newrow->>'approved_at')::timestamptz IS DISTINCT FROM qa.recorded_at THEN
     RAISE EXCEPTION 'Independent correction review unavailable' USING ERRCODE='23514'; END IF;
    -- Timestamp instants checked above; preserve their original JSON encoding.
    expected_row:=oldrow || jsonb_build_object(
      'analytical_value',oldrow->'analytical_value' || c.proposed_value || jsonb_build_object(
        'canonical_value_text',c.proposed_value->>'canonical_value','entered_by',c.recorded_by,
        'entered_at',newrow->'analytical_value'->'entered_at','reviewed_by',review.actor_id,
        'reviewed_at',newrow->'analytical_value'->'reviewed_at',
        'revision_number',coalesce((oldrow->'analytical_value'->>'revision_number')::integer,0)+1),
      'approved_at',newrow->'approved_at','approver_name',qa.actor_name,
      'analytical_correction',jsonb_build_object('request_id',req.id,'candidate_revision',c.revision,'source_version',req.source_version,
        'source_pdf_sha256',req.source_pdf_sha256,'reason',c.reason,'approval_event',qa.event_no,'evidence_token',qa.evidence_token));
    IF newrow IS DISTINCT FROM expected_row THEN
     RAISE EXCEPTION 'Issued correction differs from independently approved candidate' USING ERRCODE='23514'; END IF;
    rows_by_id:=jsonb_set(rows_by_id,ARRAY[oldrow->>'result_id'],newrow,false);
   END LOOP;
  ELSIF kind<>'scope' OR current_scope IS NOT DISTINCT FROM previous_scope THEN
   RAISE EXCEPTION 'Invalid reporting scope history' USING ERRCODE='23514';
  END IF;
  -- Exact result set for this version: no dropped measured rows, unexpected
  -- calculated results, or altered historical rows outside the approved request.
  SELECT coalesce(jsonb_agg(v ORDER BY v->>'result_id'),'[]'::jsonb) INTO expected FROM jsonb_each(rows_by_id) AS item(k,v)
   WHERE current_scope OR v->'analytical_value'->>'is_calculated'='false';
  SELECT coalesce(jsonb_agg(v ORDER BY v->>'result_id'),'[]'::jsonb) INTO actual FROM jsonb_array_elements(a.manifest->'results') v;
  IF actual IS DISTINCT FROM expected THEN
   RAISE EXCEPTION 'Issued certificate history differs from authorized analytical evidence' USING ERRCODE='23514'; END IF;
  previous_version:=a.version; previous_scope:=current_scope; previous_hash:=encode(pg_catalog.sha256(a.pdf_bytes),'hex');
 END LOOP;
 RETURN (SELECT coalesce(jsonb_agg(rows_by_id->(v->>'result_id') ORDER BY ord),'[]'::jsonb)
   FROM jsonb_array_elements(_base) WITH ORDINALITY AS item(v,ord));
END;
$replay$;
REVOKE ALL ON FUNCTION public.certificate_scope_replay_rows(uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.certificate_amendment_source(
 _actor uuid,_project_id uuid,_include_calculated boolean,_expected_version integer,_reason text
) RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE
 original public.issued_certificates%ROWTYPE;
 latest public.issued_certificate_amendments%ROWTYPE;
 prior jsonb;
 full_source jsonb;
 selected_source jsonb;
 current_version integer;
 normalized_reason text:=btrim(_reason);
 result jsonb;
 replayed_rows jsonb;
BEGIN
 IF _expected_version IS NULL OR _expected_version NOT BETWEEN 1 AND 999
    OR normalized_reason IS NULL OR length(normalized_reason) NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'Current certificate version and amendment reason required' USING ERRCODE='22023';
 END IF;
 -- The existing source RPC verifies a named current QA officer, tenant,
 -- complete released approvals and the explicit inclusion decision.
 selected_source:=public.certificate_source(_actor,_project_id,_include_calculated)::jsonb;
 full_source:=CASE WHEN _include_calculated THEN selected_source
   ELSE public.certificate_source(_actor,_project_id,true)::jsonb END;
 SELECT * INTO original FROM public.issued_certificates
   WHERE project_id=_project_id AND organization_id=(selected_source->>'organization_id')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Original issued certificate required' USING ERRCODE='23514'; END IF;
 SELECT * INTO latest FROM public.issued_certificate_amendments
   WHERE project_id=_project_id AND organization_id=original.organization_id
   ORDER BY version DESC LIMIT 1;
 current_version:=coalesce(latest.version,1);
 prior:=coalesce(latest.manifest,original.manifest);
 IF current_version<>_expected_version THEN
   RAISE EXCEPTION 'Certificate version changed; retrieve the latest before amendment' USING ERRCODE='PT409';
 END IF;
 IF prior->'include_calculated' IS NOT DISTINCT FROM to_jsonb(_include_calculated) THEN
   RAISE EXCEPTION 'No reporting scope change requested' USING ERRCODE='23514';
 END IF;
 -- Start with the unchanged original approval evidence, then replay the
 -- independently approved immutable analytical corrections in version order.
 IF original.release_date IS DISTINCT FROM (full_source->>'release_date')::date THEN
  RAISE EXCEPTION 'Released analytical evidence differs from issued record; separate correction required' USING ERRCODE='23514'; END IF;
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(full_source->'results') AS candidate(v)
    WHERE v->'analytical_value'->>'is_calculated'='true') THEN
   RAISE EXCEPTION 'No calculated result scope to amend' USING ERRCODE='23514'; END IF;
 replayed_rows:=public.certificate_scope_replay_rows(original.organization_id,_project_id,full_source->'results');
 IF NOT _include_calculated THEN
  SELECT coalesce(jsonb_agg(v ORDER BY ord),'[]'::jsonb) INTO replayed_rows
   FROM jsonb_array_elements(replayed_rows) WITH ORDINALITY AS item(v,ord)
   WHERE v->'analytical_value'->>'is_calculated'='false';
 END IF;
 -- Freeze original lab/client/project metadata, release date and number.
 -- Only reporting scope, the current named authorizer and amendment fields
 -- may differ; actual analytical data come from immutable approval snapshots.
 result:=original.manifest || jsonb_build_object(
   'version',current_version+1,'amends_version',current_version,
   'original_certificate_number',original.certificate_number,
   'amendment_reason',normalized_reason,
   'amendment_date',(statement_timestamp() AT TIME ZONE 'Africa/Lagos')::date,
   'issuer_id',_actor,'issuer_name',selected_source->>'issuer_name',
   'include_calculated',_include_calculated,
   'excluded_calculated_count',selected_source->'excluded_calculated_count',
   'results',replayed_rows);
 IF octet_length(result::text)>5000000 THEN
   RAISE EXCEPTION 'Amended certificate source too large' USING ERRCODE='54000';
 END IF;
 RETURN result::text;
END;
$$;
