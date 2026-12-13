-- #40/#42: fingerprint the exact stored PDF at authorized retrieval/export.
-- No new storage access, signature assertion, or mutation permission.
-- #40/#9: bind immutable artifact retrieval to the actor and laboratory
-- that initiated the UI action. Reuse the existing department/role guard.
CREATE OR REPLACE FUNCTION public.get_issued_certificate_for_actor(
 _expected_actor uuid,_expected_lab uuid,_project_id uuid,_version integer DEFAULT NULL
) RETURNS text LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $cert$
DECLARE actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id(); artifact text;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
   OR lab IS DISTINCT FROM _expected_lab THEN
   RAISE EXCEPTION 'Certificate retrieval identity changed' USING ERRCODE='42501';
 END IF;
 artifact:=public.get_issued_certificate_version(_project_id,_version);
 IF artifact IS NULL THEN RETURN NULL; END IF;
 RETURN (artifact::jsonb||jsonb_build_object('retrieved_by',actor,
   'organization_id',lab,'project_id',_project_id,
   'pdf_sha256',pg_catalog.encode(pg_catalog.sha256(pg_catalog.decode(artifact::jsonb->>'pdf_base64','base64')),'hex')))::text;
END;
$cert$;
REVOKE ALL ON FUNCTION public.get_issued_certificate_for_actor(uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_issued_certificate_for_actor(uuid,uuid,uuid,integer) TO authenticated;

-- #42 DATA-08: bounded collection downloads; each request is a consistent
-- read, not a multi-request snapshot. No new retention or write permissions.
CREATE OR REPLACE FUNCTION public.export_laboratory_archive_page(
 _expected_actor uuid,_expected_lab uuid,_collection text,
 _after text DEFAULT NULL,_limit integer DEFAULT 100
) RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path='' SET timezone='UTC'
AS $archive$
DECLARE
 actor uuid:=auth.uid(); lab uuid:=public.get_my_org_id();
 tbl text; k text:='x.id::text'; scope text:='x.organization_id=$1';
 payload text:='to_jsonb(x)-''export_key'''; n integer:=_limit;
 rows jsonb; more boolean; total bigint; answer jsonb;
BEGIN
 IF actor IS NULL OR lab IS NULL OR actor IS DISTINCT FROM _expected_actor
 OR lab IS DISTINCT FROM _expected_lab OR NOT EXISTS (
 SELECT 1 FROM public.user_roles u WHERE u.user_id=actor AND u.organization_id=lab
 AND u.role='admin'::public.lab_role) THEN
   RAISE EXCEPTION 'Laboratory administrator access required' USING ERRCODE='42501';
 END IF;
 IF _limit IS NULL OR _limit NOT BETWEEN 1 AND 200 OR
 (_after IS NOT NULL AND length(_after) NOT BETWEEN 1 AND 128) THEN
   RAISE EXCEPTION 'Invalid page request' USING ERRCODE='22023';
 END IF;
 CASE _collection
 WHEN 'clients' THEN tbl:='clients';
 WHEN 'projects' THEN tbl:='projects';
 WHEN 'samples' THEN tbl:='samples';
 WHEN 'results' THEN tbl:='results';
 WHEN 'departments' THEN tbl:='departments';
 WHEN 'parameters' THEN tbl:='parameters';
 WHEN 'parameter_configs' THEN tbl:='parameter_configs';
 WHEN 'methods' THEN tbl:='methods';
 WHEN 'test_packages' THEN tbl:='test_packages';
 WHEN 'test_package_parameters' THEN tbl:='test_package_parameters';
 WHEN 'calculation_rule_configs' THEN tbl:='calculation_rule_configs';
 WHEN 'validation_rule_configs' THEN tbl:='validation_rule_configs';
 WHEN 'validation_errors' THEN tbl:='validation_errors';
 WHEN 'compliance_documents' THEN tbl:='compliance_documents';
 WHEN 'user_roles' THEN tbl:='user_roles';
 WHEN 'result_calculation_provenance' THEN tbl:='result_calculation_provenance';
 WHEN 'organizations' THEN tbl:='organizations'; scope:='x.id=$1';
 WHEN 'profiles' THEN tbl:='profiles';
   payload:='jsonb_build_object(''id'',x.id,''organization_id'',x.organization_id,''full_name'',x.full_name,''email'',x.email,''created_at'',x.created_at,''updated_at'',x.updated_at)';
 WHEN 'lab_settings' THEN tbl:='lab_settings';
   scope:=scope||' AND x.setting_key IN (''lab_name'',''lab_short_name'',''lab_address'',''lab_phone'',''lab_email'',''lab_accreditation'',''lab_tagline'',''lab_type'')';
   payload:='jsonb_build_object(''id'',x.id,''organization_id'',x.organization_id,''setting_key'',x.setting_key,''setting_value'',x.setting_value,''description'',x.description,''created_at'',x.created_at,''updated_at'',x.updated_at)';
 WHEN 'approval_snapshots' THEN tbl:='result_approval_snapshots'; k:='x.result_id::text||''/''||x.approved_at::text';
 WHEN 'audit_events' THEN tbl:='audit_logs';
   scope:=scope||' AND x.entity_type IN (''projects'',''samples'',''results'',''parameters'',''parameter_configs'',''methods'',''calculation_rule_configs'',''validation_rule_configs'',''user_roles'')';
   payload:='jsonb_build_object(''id'',x.id,''organization_id'',x.organization_id,''entity_type'',x.entity_type,''entity_id'',x.entity_id,''action'',x.action,''user_id'',x.user_id,''actor_source'',x.actor_source,''created_at'',x.created_at,''previous_value'',x.previous_value,''new_value'',x.new_value,''reason'',x.reason)';
 WHEN 'issued_certificates' THEN tbl:='issued_certificates'; k:='x.project_id::text'; n:=1;
   payload:='(to_jsonb(x)-''export_key''-''pdf_bytes'')||jsonb_build_object(''pdf_base64'',encode(x.pdf_bytes,''base64''),''pdf_sha256'',encode(pg_catalog.sha256(x.pdf_bytes),''hex''))';
 WHEN 'certificate_amendments' THEN tbl:='issued_certificate_amendments'; k:='x.project_id::text||''/''||lpad(x.version::text,4,''0'')'; n:=1;
   payload:='(to_jsonb(x)-''export_key''-''pdf_bytes'')||jsonb_build_object(''pdf_base64'',encode(x.pdf_bytes,''base64''),''pdf_sha256'',encode(pg_catalog.sha256(x.pdf_bytes),''hex''))';
 ELSE RAISE EXCEPTION 'Unknown archive collection' USING ERRCODE='22023';
 END CASE;
 -- The table, expressions and projection above are fixed server choices.
 -- Look ahead by identity, not by encoding a second certificate.
 EXECUTE format(
 'WITH keys AS MATERIALIZED (
 SELECT (%s) COLLATE "C" AS export_key FROM public.%I x
 WHERE %s AND ($2 IS NULL OR (%s) COLLATE "C" > $2 COLLATE "C")
 ORDER BY export_key LIMIT ($3+1)
 ), chosen AS MATERIALIZED (SELECT export_key FROM keys ORDER BY export_key LIMIT $3),
 data AS (SELECT x.*,c.export_key FROM public.%I x JOIN chosen c ON (%s) COLLATE "C"=c.export_key WHERE %s)
 SELECT coalesce(jsonb_agg(jsonb_build_object(''key'',x.export_key,''record'',%s) ORDER BY x.export_key),''[]''::jsonb),
 (SELECT count(*) FROM keys)>$3,(SELECT count(*) FROM public.%I x WHERE %s) FROM data x',
 k,tbl,scope,k,tbl,k,scope,payload,tbl,scope)
 INTO rows,more,total USING lab,_after,n;
 IF jsonb_array_length(rows)>n OR (more AND jsonb_array_length(rows)<>n) THEN
 RAISE EXCEPTION 'Ambiguous archive page' USING ERRCODE='23514'; END IF;
 answer:=jsonb_build_object('schema_version',1,'archive_type','laboratory_operational_page',
 'organization_id',lab,'exported_by',actor,'exported_at',statement_timestamp(),
 'collection',_collection,'after',_after,'page_size',n,'total_count',total,
 'has_more',more,'next_cursor',CASE WHEN more THEN rows->(jsonb_array_length(rows)-1)->>'key' END,
 'records',rows,'coverage',jsonb_build_object('full_database_backup',false,'cross_page_snapshot',false,
 'excluded','Authentication records, invitations, notifications, unrecognized settings, non-analytical audit and binary objects other than issued certificates'));
 IF octet_length(answer::text)>20000000 THEN
 RAISE EXCEPTION 'Archive page too large; reduce page size or arrange controlled offline export' USING ERRCODE='54000'; END IF;
 RETURN answer::text;
END;
$archive$;
REVOKE ALL ON FUNCTION public.export_laboratory_archive_page(uuid,uuid,text,text,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.export_laboratory_archive_page(uuid,uuid,text,text,integer) TO authenticated;
