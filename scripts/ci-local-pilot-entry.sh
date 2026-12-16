  # A separate, non-released synthetic project exercises the browser's actual
  # save/submit/review RPCs with the signed-in role-only accounts above.
  local entry_project=f4800000-0000-4000-8000-000000000005
  local entry_sample=f4800000-0000-4000-8000-000000000006
  local entry_result entry_revision entry_payload entry_item entry_value wrong_result wrong_revision conflict_code
  local entry_rows review_items review_body
  "${db[@]}" psql "${psql_args[@]}" <<'SQL' >/dev/null
BEGIN;
INSERT INTO public.projects(id,code,title,client_id,organization_id) VALUES
 ('f4800000-0000-4000-8000-000000000005','SYN-HTTP','Synthetic authenticated entry','f4700000-0000-4000-8000-000000000004','f4700000-0000-4000-8000-000000000001');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES
 ('f4800000-0000-4000-8000-000000000006','f4800000-0000-4000-8000-000000000005','SYN-HTTP-1','surface_water',current_date,'f4700000-0000-4000-8000-000000000001');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,entered_value,canonical_value,entered_unit,canonical_unit,is_below_mdl) VALUES
 ('f4800000-0000-4000-8000-000000000060','f4800000-0000-4000-8000-000000000006','f4700000-0000-4000-8000-000000000050','f4700000-0000-4000-8000-000000000002','f4700000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false),
 ('f4800000-0000-4000-8000-000000000061','f4800000-0000-4000-8000-000000000006','f4700000-0000-4000-8000-000000000051','f4700000-0000-4000-8000-000000000002','f4700000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false),
 ('f4800000-0000-4000-8000-000000000062','f4800000-0000-4000-8000-000000000006','f4700000-0000-4000-8000-000000000052','f4700000-0000-4000-8000-000000000002','f4700000-0000-4000-8000-000000000001','draft',NULL,NULL,NULL,NULL,false);
COMMIT;
SQL
  entry_read() {
    curl "${H[@]}" --fail -H "Authorization: Bearer $1" "$api/rest/v1/results?select=id,updated_at,status,entered_by,reviewed_by,approved_by,entered_value,canonical_value,canonical_unit&sample_id=eq.$entry_sample&$2&order=id"
  }
  entry_conflict() {
    local session=$1 endpoint=$2 payload=$3
    conflict_code=$(curl "${H[@]}" -H "Authorization: Bearer $session" -o "$work/response.json" -w '%{http_code}' "$api/$endpoint" --data "$payload")
    [[ "$conflict_code" =~ ^[45][0-9][0-9]$ ]]
    jq -e '.code=="40001"' "$work/response.json" >/dev/null
  }
  verify_entry_as_analyst() {
    case "$role" in
      wet_chemistry_analyst) entry_result=f4800000-0000-4000-8000-000000000060; wrong_result=f4800000-0000-4000-8000-000000000061; entry_value=40.0 ;;
      instrumentation_analyst) entry_result=f4800000-0000-4000-8000-000000000061; wrong_result=f4800000-0000-4000-8000-000000000062; entry_value=0.5 ;;
      microbiology_analyst) entry_result=f4800000-0000-4000-8000-000000000062; wrong_result=f4800000-0000-4000-8000-000000000060; entry_value=12 ;;
      *) return 1 ;;
    esac
    entry_rows=$(entry_read "$token" "id=eq.$entry_result")
    entry_revision=$(jq -er --arg id "$entry_result" 'select(length==1 and .[0].id==$id and .[0].status=="draft" and .[0].entered_value==null) | .[0].updated_at | select(type=="string" and length>0)' <<<"$entry_rows")
    entry_payload=$(jq -nc --arg a "$actor" --arg l "$pilot_lab" --arg p "$entry_project" --arg id "$entry_result" --arg rev "$entry_revision" --arg v "$entry_value" --arg u "$unit" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_updates:[{id:$id,expectedUpdatedAt:$rev,patch:{entered_value:$v,canonical_value:($v|tonumber),entered_unit:$u,canonical_unit:$u,is_below_mdl:false}}]}')
    request "$token" rest/v1/rpc/save_draft_results_for_actor "$(jq --arg a "$pilot_admin_id" '._expected_actor=$a' <<<"$entry_payload")" 403
    # Exact current revision, not an artificial stale token, for the unauthorized row.
    wrong_revision=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT updated_at::text FROM public.results WHERE id='$wrong_result'")
    test -n "$wrong_revision"
    entry_conflict "$token" rest/v1/rpc/save_draft_results_for_actor "$(jq --arg id "$wrong_result" --arg rev "$wrong_revision" '._updates += [ (._updates[0] | .id=$id | .expectedUpdatedAt=$rev) ]' <<<"$entry_payload")"
    # A rejected mixed batch must not alter the own row or its version.
    test "$(entry_read "$token" "id=eq.$entry_result" | jq -cS .)" = "$(jq -cS . <<<"$entry_rows")"
    request "$token" rest/v1/rpc/save_draft_results_for_actor "$entry_payload" 200
    jq -e '.==1' "$work/response.json" >/dev/null
    entry_conflict "$token" rest/v1/rpc/save_draft_results_for_actor "$entry_payload"
    entry_rows=$(entry_read "$token" "id=eq.$entry_result")
    entry_item=$(jq -ce --arg id "$entry_result" --arg a "$actor" --arg v "$entry_value" --arg u "$unit" --arg rev "$entry_revision" 'select(length==1 and (.[0] | .id==$id and .entered_by==$a and .status=="draft" and .entered_value==$v and .canonical_value==($v|tonumber) and .canonical_unit==$u and .updated_at!=$rev)) | .[0] | {id,expectedUpdatedAt:.updated_at}' <<<"$entry_rows")
    entry_payload=$(jq -nc --arg a "$actor" --arg l "$pilot_lab" --arg p "$entry_project" --arg d "$dept" --argjson item "$entry_item" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_department_id:$d,_items:[$item]}')
    entry_conflict "$token" rest/v1/rpc/submit_draft_results_for_actor "$(jq --arg rev "$entry_revision" '._items[0].expectedUpdatedAt=$rev' <<<"$entry_payload")"
    request "$token" rest/v1/rpc/submit_draft_results_for_actor "$entry_payload" 200
    jq -e '.==1' "$work/response.json" >/dev/null
    entry_read "$token" "id=eq.$entry_result" | jq -e --arg a "$actor" 'length==1 and (.[0] | .status=="pending_review" and .entered_by==$a and .reviewed_by==null and .approved_by==null)' >/dev/null
  }
  verify_entry_review() {
    local stage=$1 session=$2 reviewer=$3 next_status=$4 forbidden_session=$5 forbidden_actor=$6
    entry_rows=$(entry_read "$session" 'id=not.is.null')
    review_items=$(jq -ce --arg s "$stage" 'select(length==3 and all(.[]; .status==$s)) | map({id,expectedUpdatedAt:.updated_at})' <<<"$entry_rows")
    review_body=$(jq -nc --arg a "$reviewer" --arg l "$pilot_lab" --arg p "$entry_project" --arg s "$stage" --argjson items "$review_items" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_stage:$s,_action:"approve",_items:$items}')
    request "$forbidden_session" rest/v1/rpc/transition_review_results_for_actor "$(jq --arg a "$forbidden_actor" '._expected_actor=$a' <<<"$review_body")" 403
    request "$session" rest/v1/rpc/transition_review_results_for_actor "$review_body" 200
    jq -e '.==3' "$work/response.json" >/dev/null
    entry_read "$session" 'id=not.is.null' | jq -e --arg s "$next_status" --arg a "$reviewer" 'length==3 and all(.[]; .status==$s and (if $s=="reviewed" then .reviewed_by==$a and .approved_by==null else .approved_by==$a and .reviewed_by!=$a and .entered_by!=$a end))' >/dev/null
  }
  verify_entry_completed() {
    curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_qa_token" "$api/rest/v1/samples?select=id,status&id=eq.$entry_sample" | jq -e --arg id "$entry_sample" '.==[{id:$id,status:"completed"}]' >/dev/null
    test "$("${db[@]}" psql "${psql_args[@]}" -v s="$entry_sample" -v q="$pilot_qa_id" -v r="$pilot_reader_id" <<'SQL'
SELECT count(*) FROM public.results r JOIN public.result_approval_snapshots a
 ON a.result_id=r.id AND a.approved_at=r.approved_at AND a.approved_by=r.approved_by
 WHERE r.sample_id=:'s'::uuid AND r.status='approved' AND r.approved_by=:'q'::uuid
 AND r.reviewed_by=:'r'::uuid AND r.entered_by NOT IN (r.reviewed_by,r.approved_by)
 AND (a.analytical_value->>'canonical_value')::numeric=r.canonical_value;
SQL
)" = 3
    verify_entry_release_and_certificate
  }

  verify_entry_release_and_certificate() {
    local release_body issue retrieval digest number archive
    number=COA-F4800000000040008000000000000005
    release_body=$(jq -nc --arg a "$pilot_admin_id" --arg l "$pilot_lab" --arg p "$entry_project" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_release_notes:"Synthetic authenticated release"}')
    # Bind the actual QA identity: approval alone is not release permission.
    request "$pilot_qa_token" rest/v1/rpc/release_project_for_actor "$(jq --arg a "$pilot_qa_id" '._expected_actor=$a' <<<"$release_body")" 403
    request "$pilot_admin_token" rest/v1/rpc/release_project_for_actor "$(jq --arg a "$pilot_qa_id" '._expected_actor=$a' <<<"$release_body")" 403
    request "$pilot_admin_token" rest/v1/rpc/release_project_for_actor "$release_body" 204
    curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_admin_token" "$api/rest/v1/projects?select=id,status,released_by,released_at,release_notes,results_issued_date&id=eq.$entry_project" | jq -e --arg p "$entry_project" --arg a "$pilot_admin_id" 'length==1 and (.[0] | .id==$p and .status=="completed" and .released_by==$a and .release_notes=="Synthetic authenticated release" and (.released_at|type)=="string" and (.results_issued_date|type)=="string")' >/dev/null
    curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_qa_token" "$api/rest/v1/samples?select=id,status&id=eq.$entry_sample" | jq -e --arg s "$entry_sample" '.==[{id:$s,status:"released"}]' >/dev/null
    issue=$(jq -nc --arg p "$entry_project" --arg a "$pilot_qa_id" --arg l "$pilot_lab" '{projectId:$p,includeCalculated:false,confirmAuthorization:true,expectedActor:$a,expectedLab:$l}')
    request "$pilot_reader_token" functions/v1/issue-certificate "$(jq --arg a "$pilot_reader_id" '.expectedActor=$a' <<<"$issue")" 409
    request "$pilot_qa_token" functions/v1/issue-certificate "$issue" 200
    jq -e --arg n "$number" '.number==$n and .version==1' "$work/response.json" >/dev/null
    retrieval=$(jq -nc --arg p "$entry_project" --arg a "$pilot_qa_id" --arg l "$pilot_lab" '{_project_id:$p,_expected_actor:$a,_expected_lab:$l,_version:1}')
    request "$pilot_qa_token" rest/v1/rpc/get_issued_certificate_for_actor "$retrieval" 200
    jq -er --arg n "$number" 'fromjson | select(.number==$n and .version==1 and .issuer_name=="CI Pilot QA") | .pdf_base64' "$work/response.json" | base64 --decode > "$work/entry.pdf"
    digest=$(sha256sum "$work/entry.pdf" | cut -d ' ' -f 1)
    jq -e --arg d "$digest" 'fromjson | .pdf_sha256==$d' "$work/response.json" >/dev/null
    pdftotext "$work/entry.pdf" "$work/entry.txt"
    grep -Fq 'Number of samples: 1' "$work/entry.txt"
    grep -Fq 'Authenticated QA issuance authorization: CI Pilot QA' "$work/entry.txt"
    awk -v approver='CI Pilot QA' -f scripts/verify-three-department-certificate.awk "$work/entry.txt"
    request "$pilot_reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --arg a "$pilot_reader_id" '._expected_actor=$a' <<<"$retrieval")" 200
    jq -er --arg n "$number" --arg d "$digest" 'fromjson | select(.number==$n and .version==1 and .pdf_sha256==$d) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/entry-reader.pdf"
    cmp "$work/entry.pdf" "$work/entry-reader.pdf"
    request "$admin_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --arg a "$other_id" --arg l "$other_lab" '._expected_actor=$a | ._expected_lab=$l' <<<"$retrieval")" 403
    request "$pilot_qa_token" functions/v1/issue-certificate "$issue" 409
    archive=$(jq -nc --arg p "$entry_project" '{_project_id:$p}')
    request "$pilot_qa_token" rest/v1/rpc/export_released_project_records "$archive" 403
    request "$pilot_admin_token" rest/v1/rpc/export_released_project_records "$archive" 200
    jq -er 'fromjson' "$work/response.json" > "$work/entry-archive.json"
    jq -e --arg p "$entry_project" --arg l "$pilot_lab" --arg a "$pilot_admin_id" --arg q "$pilot_qa_id" --arg r "$pilot_reader_id" --arg n "$number" --arg d "$digest" '
      .organization_id==$l and .exported_by==$a and (.project | .id==$p and .released_by==$a and .status=="completed")
      and (.samples|length)==1 and (.samples[0].status=="released")
      and (.issued_certificate | .certificate_number==$n and .version==1 and .pdf_sha256==$d and .issued_by==$q)
      and ([.results[] | {id,canonical_value,is_calculated}]|sort_by(.id))==[
        {id:"f4800000-0000-4000-8000-000000000060",canonical_value:40,is_calculated:false},
        {id:"f4800000-0000-4000-8000-000000000061",canonical_value:0.5,is_calculated:false},
        {id:"f4800000-0000-4000-8000-000000000062",canonical_value:12,is_calculated:false}]
      and all(.results[]; .status=="approved" and .approved_by==$q and .reviewed_by==$r and .entered_by!=$q and .entered_by!=$r)
      and (.approval_snapshots|length)==3
      and (. as $archive | all(.results[]; . as $row | any($archive.approval_snapshots[]; .result_id==$row.id and .approved_by==$q and .approved_at==$row.approved_at and .analytical_value.canonical_value==$row.canonical_value)))
    ' "$work/entry-archive.json" >/dev/null
    jq -er '.issued_certificate.pdf_base64' "$work/entry-archive.json" | base64 --decode > "$work/entry-archive.pdf"
    cmp "$work/entry.pdf" "$work/entry-archive.pdf"
    printf 'Authenticated entry project: actual release, QA issuance, exact approved values, independent reader, and archive verified.\n'
  }
