-- #26 RES-04: version-bound optional analysis details for assigned measured drafts.
CREATE OR REPLACE FUNCTION public.save_draft_results(_project_id uuid, _updates jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  lab uuid := public.get_my_org_id();
  item jsonb;
  patch jsonb;
  target uuid;
  expected timestamptz;
  affected integer;
  saved integer := 0;
BEGIN
  IF actor IS NULL OR lab IS NULL THEN
    RAISE EXCEPTION 'Laboratory login required' USING ERRCODE='42501';
  END IF;
  IF _updates IS NULL OR jsonb_typeof(_updates) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid draft batch' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(_updates) NOT BETWEEN 1 AND 5000 THEN
    RAISE EXCEPTION 'Draft batch must contain 1 to 5000 results' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(_updates) e
    WHERE jsonb_typeof(e) IS DISTINCT FROM 'object'
      OR jsonb_typeof(e->'id') IS DISTINCT FROM 'string'
      OR jsonb_typeof(e->'expectedUpdatedAt') IS DISTINCT FROM 'string'
      OR jsonb_typeof(e->'patch') IS DISTINCT FROM 'object') THEN
    RAISE EXCEPTION 'Invalid draft batch item' USING ERRCODE='22023';
  END IF;
  IF (SELECT count(DISTINCT (e->>'id')::uuid) FROM jsonb_array_elements(_updates) e)
      <> jsonb_array_length(_updates) THEN
    RAISE EXCEPTION 'Duplicate result in draft batch' USING ERRCODE='22023';
  END IF;
  -- Consistent ordering; no partial commits. Any failed row aborts the RPC.
  FOR item IN SELECT e FROM jsonb_array_elements(_updates) e ORDER BY (e->>'id')::uuid LOOP
    target := (item->>'id')::uuid;
    expected := (item->>'expectedUpdatedAt')::timestamptz;
    patch := item->'patch';
    IF patch='{}'::jsonb OR EXISTS (SELECT 1 FROM jsonb_object_keys(patch) k
      WHERE k NOT IN ('entered_value','entered_unit','canonical_value','canonical_unit',
                      'qualifier','is_below_mdl','analyst_notes','analysis_date','batch_id','instrument_id')) THEN
      RAISE EXCEPTION 'Unsupported draft change' USING ERRCODE='22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_each(patch) j WHERE j.key IN ('analysis_date','batch_id','instrument_id') AND jsonb_typeof(j.value) NOT IN ('string','null')) THEN
      RAISE EXCEPTION 'Analysis details must be text or null' USING ERRCODE='22023';
    END IF;
    IF patch?'analysis_date' AND patch->>'analysis_date' IS NOT NULL
       AND (patch->>'analysis_date') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
      RAISE EXCEPTION 'Use an ISO analysis date' USING ERRCODE='22023';
    END IF;
    UPDATE public.results r SET
      entered_value=CASE WHEN patch?'entered_value' THEN patch->>'entered_value' ELSE r.entered_value END,
      entered_unit=CASE WHEN patch?'entered_unit' THEN patch->>'entered_unit' ELSE r.entered_unit END,
      canonical_value=CASE WHEN patch?'canonical_value' THEN (patch->>'canonical_value')::numeric ELSE r.canonical_value END,
      canonical_unit=CASE WHEN patch?'canonical_unit' THEN patch->>'canonical_unit' ELSE r.canonical_unit END,
      qualifier=CASE WHEN patch?'qualifier' THEN patch->>'qualifier' ELSE r.qualifier END,
      is_below_mdl=CASE WHEN patch?'is_below_mdl' THEN (patch->>'is_below_mdl')::boolean ELSE r.is_below_mdl END,
      analyst_notes=CASE WHEN patch?'analyst_notes' THEN patch->>'analyst_notes' ELSE r.analyst_notes END,
      analysis_date=CASE WHEN patch?'analysis_date' THEN (patch->>'analysis_date')::date ELSE r.analysis_date END,
      batch_id=CASE WHEN patch?'batch_id' THEN patch->>'batch_id' ELSE r.batch_id END,
      instrument_id=CASE WHEN patch?'instrument_id' THEN patch->>'instrument_id' ELSE r.instrument_id END,
      entered_by=CASE WHEN patch?'entered_value' THEN actor ELSE r.entered_by END,
      updated_at=clock_timestamp()
    WHERE r.id=target AND r.organization_id=lab AND r.status='draft'
      AND r.is_calculated IS NOT TRUE AND r.updated_at=expected
      AND (NOT (patch ?| ARRAY['analysis_date','batch_id','instrument_id']) OR r.entered_by=actor)
      AND EXISTS (SELECT 1 FROM public.samples s WHERE s.id=r.sample_id
        AND s.project_id=_project_id AND s.organization_id=lab);
    GET DIAGNOSTICS affected = ROW_COUNT;
    IF affected<>1 THEN
      RAISE EXCEPTION 'Draft batch conflict: a result changed or is not editable. No batch changes were committed.'
        USING ERRCODE='PT409';
    END IF;
    saved:=saved+1;
  END LOOP;
  RETURN saved;
END;
$$;

-- Preserve historical rows. Validate newly entered dates without requiring optional metadata.
CREATE FUNCTION public.guard_result_analysis_date()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $date$
BEGIN
 IF auth.uid() IS NULL OR NEW.analysis_date IS NULL THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN
   IF NEW.analysis_date IS NOT DISTINCT FROM OLD.analysis_date THEN RETURN NEW; END IF;
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.samples s WHERE s.id=NEW.sample_id
   AND s.organization_id=NEW.organization_id AND s.collection_date<=NEW.analysis_date) THEN
   RAISE EXCEPTION 'Analysis date cannot precede sample collection or sample is unavailable' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$date$;
REVOKE ALL ON FUNCTION public.guard_result_analysis_date() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER zzzz_guard_result_analysis_date BEFORE INSERT OR UPDATE OF analysis_date ON public.results
 FOR EACH ROW EXECUTE FUNCTION public.guard_result_analysis_date();
-- #29 RES-19: a note-only draft change must not rewrite the measurement
-- entry timestamp. The earlier result workflow/RLS triggers remain authoritative.
-- Trigger ordering places this after the existing result workflow guard.
CREATE OR REPLACE FUNCTION public.preserve_draft_note_entry_time()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $note$
BEGIN
 IF OLD.status='draft' AND NEW.status='draft'
   AND OLD.is_calculated IS NOT TRUE AND NEW.is_calculated IS NOT TRUE
   AND (to_jsonb(NEW)-ARRAY['analyst_notes','analysis_date','batch_id','instrument_id','entered_at','updated_at'])
       IS NOT DISTINCT FROM (to_jsonb(OLD)-ARRAY['analyst_notes','analysis_date','batch_id','instrument_id','entered_at','updated_at']) THEN
   NEW.entered_at:=OLD.entered_at;
 END IF;
 RETURN NEW;
END;
$note$;
-- #35/#40: latest isolated scale rehearsal (50425803821) timed out during
-- QA approval. The rollback-only profile measured 4,000 snapshot trigger
-- calls (706ms on the profiled connection), including repeated actor and
-- catalogue queries. Insert the same immutable evidence in one statement.
-- The invoker transition guard, RLS, project locks, matrix checks, actual
-- timestamps and actor checks remain unchanged. Do not raise the timeout.
CREATE OR REPLACE FUNCTION public.capture_result_approval_snapshot()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $capture$
DECLARE
 actor uuid := auth.uid();
 lab uuid;
 actor_name text;
 expected_count bigint;
 inserted_count bigint;
BEGIN
 -- Offline fixtures and maintenance still cannot manufacture approval evidence.
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT count(*) INTO expected_count
 FROM approval_new n LEFT JOIN approval_old o ON o.id=n.id
 WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status;
 IF expected_count=0 THEN RETURN NULL; END IF;
 lab:=public.get_my_org_id();
 IF lab IS NULL OR NOT public.has_role(actor,'qa_officer'::public.lab_role)
 OR EXISTS (
   SELECT 1 FROM approval_new n LEFT JOIN approval_old o ON o.id=n.id
   WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status
     AND (o.id IS NULL OR n.organization_id IS DISTINCT FROM lab
          OR n.approved_by IS DISTINCT FROM actor OR n.approved_at IS NULL)
 ) THEN
   RAISE EXCEPTION 'Approval snapshot requires the actual laboratory QA approver'
     USING ERRCODE='42501';
 END IF;
 SELECT nullif(btrim(p.full_name),'') INTO actor_name
 FROM public.profiles p WHERE p.id=actor AND p.organization_id=lab;
 INSERT INTO public.result_approval_snapshots
  (result_id,organization_id,sample_id,approved_at,approved_by,approver_name,metadata,analytical_value)
 SELECT n.id,lab,n.sample_id,n.approved_at,actor,actor_name,
  jsonb_build_object(
    'parameter_config_id', c.id, 'parameter_id', p.id, 'method_id', m.id,
    'config_updated_at', c.updated_at, 'matrix', c.matrix,
    'canonical_unit', c.canonical_unit, 'mdl', c.mdl, 'loq', c.loq,
    'decimal_places', c.decimal_places, 'report_below_mdl_as', c.report_below_mdl_as,
    'parameter_name', p.name, 'parameter_abbr', p.abbreviation,
    'lab_section', p.lab_section, 'analyte_group', p.analyte_group,
    'method_code', m.code, 'method_name', m.name
  ),
  jsonb_build_object(
      'entered_value', n.entered_value, 'entered_unit', n.entered_unit,
      'canonical_value', n.canonical_value, 'canonical_unit', n.canonical_unit,
      'is_below_mdl', n.is_below_mdl, 'qualifier', n.qualifier,
      'is_calculated', n.is_calculated, 'calculation_provenance_id', n.calculation_provenance_id, 'entered_by', n.entered_by,
      'entered_at', n.entered_at, 'analysis_date', n.analysis_date, 'batch_id', n.batch_id, 'instrument_id', n.instrument_id, 'reviewed_by', n.reviewed_by,
      'reviewed_at', n.reviewed_at, 'revision_number', n.revision_number
    )
 FROM approval_new n JOIN approval_old o ON o.id=n.id
 JOIN public.parameter_configs c ON c.id=n.parameter_config_id AND c.organization_id=lab
 JOIN public.parameters p ON p.id=c.parameter_id AND p.organization_id=lab
 JOIN public.methods m ON m.id=c.method_id AND m.organization_id=lab
 WHERE n.status='approved' AND o.status IS DISTINCT FROM n.status;
 GET DIAGNOSTICS inserted_count=ROW_COUNT;
 -- A missing catalogue join must abort the entire approval, not silently
 -- produce partial snapshots. A duplicate key also aborts the statement.
 IF inserted_count<>expected_count THEN
   RAISE EXCEPTION 'Approval reporting metadata cannot be verified' USING ERRCODE='23514';
 END IF;
 RETURN NULL;
END;
$capture$;
