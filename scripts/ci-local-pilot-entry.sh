  # #36/#38/#47: verify the exact reporting RPC over authenticated HTTP, not
  # only the SQL predicate or the browser's mocked release register.
  verify_entry_readiness() {
    local total=$1 complete=$2 released=$3 results=$4 approved=$5 all=$6 ready=$7
    local session identity readiness_body
    for identity in admin qa supervisor; do
      case "$identity" in
        admin) session=$pilot_admin_token; identity=$pilot_admin_id ;;
        qa) session=$pilot_qa_token; identity=$pilot_qa_id ;;
        supervisor) session=$pilot_reader_token; identity=$pilot_reader_id ;;
      esac
      readiness_body=$(jq -nc --arg a "$identity" --arg l "$pilot_lab" --arg p "$entry_project" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p}')
      request "$session" rest/v1/rpc/get_project_release_readiness_for_actor "$readiness_body" 200
      jq -e --arg a "$identity" --arg l "$pilot_lab" --arg p "$entry_project" \
        --argjson t "$total" --argjson c "$complete" --argjson r "$released" --argjson n "$results" \
        --argjson v "$approved" --argjson all "$all" --argjson ready "$ready" '
        .=={actor_id:$a,organization_id:$l,project_id:$p,total_samples:$t,completed_samples:$c,
          released_samples:$r,total_results:$n,approved_results:$v,all_approved:$all,is_ready_for_release:$ready,chronology_valid:true}
      ' "$work/response.json" >/dev/null
    done
  }
  verify_entry_readiness_denials() {
    local readiness_body
    readiness_body=$(jq -nc --arg a "$pilot_admin_id" --arg l "$pilot_lab" --arg p "$entry_project" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p}')
    request "$pilot_admin_token" rest/v1/rpc/get_project_release_readiness_for_actor "$(jq --arg a "$pilot_qa_id" '._expected_actor=$a' <<<"$readiness_body")" 403
    request "$pilot_admin_token" rest/v1/rpc/get_project_release_readiness_for_actor "$(jq --arg l "$other_lab" '._expected_lab=$l' <<<"$readiness_body")" 403
    request "$admin_token" rest/v1/rpc/get_project_release_readiness_for_actor "$(jq --arg a "$other_id" --arg l "$other_lab" '._expected_actor=$a | ._expected_lab=$l' <<<"$readiness_body")" 403
    request "$token" rest/v1/rpc/get_project_release_readiness_for_actor "$(jq --arg a "$actor" '._expected_actor=$a' <<<"$readiness_body")" 403
  }
  # Register the real synthetic sample and tests through authenticated routes.
  source scripts/ci-local-pilot-register.sh
  source scripts/ci-local-pilot-return.sh
  source scripts/ci-local-pilot-correction.sh
  source scripts/ci-local-pilot-workflow-notifications.sh
  entry_read() {
    curl "${H[@]}" --fail -H "Authorization: Bearer $1" "$api/rest/v1/results?select=id,updated_at,status,entered_by,reviewed_by,approved_by,approved_at,entered_value,canonical_value,canonical_unit&sample_id=eq.$entry_sample&$2&order=id"
  }
  entry_conflict() {
    local session=$1 endpoint=$2 payload=$3
    conflict_code=$(curl "${H[@]}" -H "Authorization: Bearer $session" -o "$work/response.json" -w '%{http_code}' "$api/$endpoint" --data "$payload")
    if [ "$conflict_code" != 409 ] || ! jq -e '.code=="PT409"' "$work/response.json" >/dev/null; then
      printf 'Synthetic optimistic conflict assertion failed for %s: expected HTTP 409 with SQLSTATE PT409, got HTTP %s, code %s\n' "$endpoint" "$conflict_code" "$(redacted_http_error_code "$work/response.json")" >&2
      return 1
    fi
  }
  verify_entry_as_analyst() {
    case "$role" in
      wet_chemistry_analyst) entry_result="$entry_ca"; wrong_result="$entry_fe"; entry_value=38 ;;
      instrumentation_analyst) entry_result="$entry_fe"; wrong_result="$entry_tc"; entry_value=0.4 ;;
      microbiology_analyst) entry_result="$entry_tc"; wrong_result="$entry_ca"; entry_value=12 ;;
      *) return 1 ;;
    esac
    request "$token" rest/v1/rpc/department_work_order_for_actor "$(jq --arg p "$entry_project" '._project_id=$p' <<<"$order_body")" 200
    jq -e --arg p "$entry_project" --arg s "$entry_sample" --arg c "$cfg" --arg d "$dept" --arg a "$actor" --arg l "$pilot_lab" --arg n "$name" --arg u "$unit" '
      .project_id==$p and .department_id==$d and .actor_id==$a and .organization_id==$l
      and (.assignments|length)==1 and (.assignments[0] | .sample_id==$s and .config_id==$c and .parameter_name==$n and .unit==$u
        and .method_code=="SYN-M" and .lab_id=="SYN-HTTP-001" and .field_id=="SYN-FIELD-1" and .matrix=="surface_water")
    ' "$work/response.json" >/dev/null
    entry_rows=$(entry_read "$token" "id=eq.$entry_result")
    entry_revision=$(jq -er --arg id "$entry_result" 'select(length==1 and .[0].id==$id and .[0].status=="draft" and .[0].entered_value==null) | .[0].updated_at | select(type=="string" and length>0)' <<<"$entry_rows")
    entry_payload=$(jq -nc --arg a "$actor" --arg l "$pilot_lab" --arg p "$entry_project" --arg id "$entry_result" --arg rev "$entry_revision" --arg v "$entry_value" --arg u "$unit" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_updates:[{id:$id,expectedUpdatedAt:$rev,patch:{entered_value:$v,canonical_value:($v|tonumber),entered_unit:$u,canonical_unit:$u,is_below_mdl:false}}]}')
    request "$token" rest/v1/rpc/save_draft_results_for_actor "$(jq --arg a "$pilot_admin_id" '._expected_actor=$a' <<<"$entry_payload")" 403
    # Exact current revision, not an artificial stale token, for the unauthorized row.
    wrong_revision=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT updated_at::text FROM public.results WHERE id='$wrong_result'")
    test -n "$wrong_revision"
    printf 'Checking mixed-department atomic draft denial for %s.\n' "$role"
    entry_conflict "$token" rest/v1/rpc/save_draft_results_for_actor "$(jq --arg id "$wrong_result" --arg rev "$wrong_revision" '._updates += [ (._updates[0] | .id=$id | .expectedUpdatedAt=$rev) ]' <<<"$entry_payload")"
    # A rejected mixed batch must not alter the own row or its version.
    test "$(entry_read "$token" "id=eq.$entry_result" | jq -cS .)" = "$(jq -cS . <<<"$entry_rows")"
    # Independent sign-ins for the same analyst simulate two workstations
    # opening the same draft before either saves. The second must never
    # silently overwrite the first, even when its proposed number differs.
    local competing_token competing_rows competing_payload
    competing_token=$(login "$email" "$password")
    verify_pilot_session "$competing_token" "$actor" "$pilot_lab" "$role" "$(jq -nc --arg d "$dept" '[$d]')"
    competing_rows=$(entry_read "$competing_token" "id=eq.$entry_result")
    test "$(jq -cS . <<<"$competing_rows")" = "$(jq -cS . <<<"$entry_rows")"
    competing_payload=$(jq '._updates[0].patch.entered_value="99" | ._updates[0].patch.canonical_value=99' <<<"$entry_payload")
    request "$token" rest/v1/rpc/save_draft_results_for_actor "$entry_payload" 200
    jq -e '.==1' "$work/response.json" >/dev/null
    printf 'Checking independent-session stale draft-save denial for %s.\n' "$role"
    entry_conflict "$competing_token" rest/v1/rpc/save_draft_results_for_actor "$competing_payload"
    entry_conflict "$token" rest/v1/rpc/save_draft_results_for_actor "$entry_payload"
    entry_rows=$(entry_read "$token" "id=eq.$entry_result")
    test "$(entry_read "$competing_token" "id=eq.$entry_result" | jq -cS .)" = "$(jq -cS . <<<"$entry_rows")"
    entry_item=$(jq -ce --arg id "$entry_result" --arg a "$actor" --arg v "$entry_value" --arg u "$unit" --arg rev "$entry_revision" 'select(length==1 and (.[0] | .id==$id and .entered_by==$a and .status=="draft" and .entered_value==$v and .canonical_value==($v|tonumber) and .canonical_unit==$u and .updated_at!=$rev)) | .[0] | {id,expectedUpdatedAt:.updated_at}' <<<"$entry_rows")
    entry_payload=$(jq -nc --arg a "$actor" --arg l "$pilot_lab" --arg p "$entry_project" --arg d "$dept" --argjson item "$entry_item" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_department_id:$d,_items:[$item]}')
    printf 'Checking stale draft-submission revision denial for %s.\n' "$role"
    entry_conflict "$token" rest/v1/rpc/submit_draft_results_for_actor "$(jq --arg rev "$entry_revision" '._items[0].expectedUpdatedAt=$rev' <<<"$entry_payload")"
    request "$token" rest/v1/rpc/submit_draft_results_for_actor "$entry_payload" 200
    jq -e '.==1' "$work/response.json" >/dev/null
    entry_read "$token" "id=eq.$entry_result" | jq -e --arg a "$actor" 'length==1 and (.[0] | .status=="pending_review" and .entered_by==$a and .reviewed_by==null and .approved_by==null)' >/dev/null
    if [ "$role" = wet_chemistry_analyst ]; then
      verify_entry_readiness_denials
      verify_entry_return_loop
      verify_entry_readiness 1 0 0 3 0 false false
    fi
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
    verify_entry_readiness 1 1 0 3 3 true true
    verify_entry_approved_correction
    verify_entry_readiness 1 1 0 3 3 true true
    verify_entry_workflow_notifications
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
    local release_body issue retrieval digest number archive correction_row correction_body
    number=COA-F4800000000040008000000000000005
    release_body=$(jq -nc --arg a "$pilot_admin_id" --arg l "$pilot_lab" --arg p "$entry_project" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_release_notes:"Synthetic authenticated release"}')
    # Bind the actual QA identity: approval alone is not release permission.
    request "$pilot_qa_token" rest/v1/rpc/release_project_for_actor "$(jq --arg a "$pilot_qa_id" '._expected_actor=$a' <<<"$release_body")" 403
    request "$pilot_admin_token" rest/v1/rpc/release_project_for_actor "$(jq --arg a "$pilot_qa_id" '._expected_actor=$a' <<<"$release_body")" 403
    request "$pilot_admin_token" rest/v1/rpc/release_project_for_actor "$release_body" 204
    verify_entry_readiness 1 1 1 3 3 true false
    request "$pilot_admin_token" rest/v1/rpc/release_project_for_actor "$release_body" 400
    verify_entry_readiness 1 1 1 3 3 true false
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
    awk -v approver='CI Pilot QA' -v calcium_display=40 -f scripts/verify-three-department-certificate.awk "$work/entry.txt"
    request "$pilot_reader_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --arg a "$pilot_reader_id" '._expected_actor=$a' <<<"$retrieval")" 200
    jq -er --arg n "$number" --arg d "$digest" 'fromjson | select(.number==$n and .version==1 and .pdf_sha256==$d) | .pdf_base64' "$work/response.json" | base64 --decode > "$work/entry-reader.pdf"
    cmp "$work/entry.pdf" "$work/entry-reader.pdf"
    request "$admin_token" rest/v1/rpc/get_issued_certificate_for_actor "$(jq --arg a "$other_id" --arg l "$other_lab" '._expected_actor=$a | ._expected_lab=$l' <<<"$retrieval")" 403
    request "$pilot_qa_token" functions/v1/issue-certificate "$issue" 409
    # After issuance even the authorized QA cannot reopen an analytical result.
    correction_row=$(entry_read "$pilot_qa_token" "id=eq.$entry_fe")
    correction_body=$(jq -ce --arg a "$pilot_qa_id" --arg l "$pilot_lab" --arg p "$entry_project" 'select(length==1 and .[0].status=="approved" and .[0].canonical_value==0.5) | .[0] | {_expected_actor:$a,_expected_lab:$l,_project_id:$p,_result_id:.id,_expected_updated_at:.updated_at,_expected_approved_at:.approved_at,_reason:"Synthetic post-issuance change must be refused"}' <<<"$correction_row")
    request "$pilot_qa_token" rest/v1/rpc/reopen_approval_for_actor "$correction_body" 403
    test "$(entry_read "$pilot_qa_token" "id=eq.$entry_fe" | jq -cS .)" = "$(jq -cS . <<<"$correction_row")"
    archive=$(jq -nc --arg p "$entry_project" '{_project_id:$p}')
    request "$pilot_qa_token" rest/v1/rpc/export_released_project_records "$archive" 403
    request "$pilot_admin_token" rest/v1/rpc/export_released_project_records "$archive" 200
    jq -er 'fromjson' "$work/response.json" > "$work/entry-archive.json"
    jq -e --arg p "$entry_project" --arg l "$pilot_lab" --arg a "$pilot_admin_id" --arg q "$pilot_qa_id" --arg r "$pilot_reader_id" --arg n "$number" --arg d "$digest" --arg s "$entry_sample" --arg ca "$entry_ca" --arg fe "$entry_fe" --arg tc "$entry_tc" '
      .organization_id==$l and .exported_by==$a and (.project | .id==$p and .created_by==$a and .released_by==$a and .status=="completed")
      and (.samples|length)==1 and (.samples[0] | .id==$s and .status=="released" and .created_by==$a and .sample_id=="SYN-HTTP-001" and .field_id=="SYN-FIELD-1" and .matrix=="surface_water")
      and (.issued_certificate | .certificate_number==$n and .version==1 and .pdf_sha256==$d and .issued_by==$q)
      and ([.results[] | {id,parameter_config_id,canonical_value,is_calculated}]|sort_by(.parameter_config_id))==[
        {id:$ca,parameter_config_id:"f4700000-0000-4000-8000-000000000050",canonical_value:40,is_calculated:false},
        {id:$fe,parameter_config_id:"f4700000-0000-4000-8000-000000000051",canonical_value:0.5,is_calculated:false},
        {id:$tc,parameter_config_id:"f4700000-0000-4000-8000-000000000052",canonical_value:12,is_calculated:false}]
      and all(.results[]; .status=="approved" and .approved_by==$q and .reviewed_by==$r and .entered_by!=$q and .entered_by!=$r)
      and (.approval_snapshots|length)==4
      and ([.approval_snapshots[] | select(.result_id==$fe) | .analytical_value.canonical_value]|sort)==[0.4,0.5]
      and ([.audit_events[] | select(.entity_id==$fe and .user_id==$q and .previous_value.status=="approved" and .new_value.status=="draft" and .new_value.revision_reason=="Synthetic approved iron transcription correction" and .previous_value.canonical_value==0.4)]|length)==1
      and (. as $archive | all(.results[]; . as $row | any($archive.approval_snapshots[]; .result_id==$row.id and .approved_by==$q and .approved_at==$row.approved_at and .analytical_value.canonical_value==$row.canonical_value)))
    ' "$work/entry-archive.json" >/dev/null
    jq -er '.issued_certificate.pdf_base64' "$work/entry-archive.json" | base64 --decode > "$work/entry-archive.pdf"
    cmp "$work/entry.pdf" "$work/entry-archive.pdf"
    printf 'Authenticated entry project: actual release, QA issuance, exact approved values, independent reader, and archive verified.\n'
  }


