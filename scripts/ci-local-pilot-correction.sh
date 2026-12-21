  # REV-12: real QA-only reopen of an approved measurement, re-entry by its
  # original analyst, independent review and a second immutable approval.
  verify_entry_approved_correction() {
    local analyst_session analyst_id row rev approval payload item review correction_reason
    local reopen_rpc=rest/v1/rpc/reopen_approval_for_actor
    correction_reason='Synthetic approved iron transcription correction'
    analyst_session=$(login ci-pilot-instrumentation_analyst@lablogic.test "$password")
    analyst_id=$(curl "${H[@]}" --fail -H "Authorization: Bearer $analyst_session" "$api/auth/v1/user" | jq -er '.id')
    row=$(entry_read "$pilot_qa_token" "id=eq.$entry_fe")
    rev=$(jq -er --arg a "$analyst_id" --arg q "$pilot_qa_id" --arg r "$pilot_reader_id" 'select(length==1 and (.[0] | .status=="approved" and .canonical_value==0.4 and .entered_by==$a and .reviewed_by==$r and .approved_by==$q)) | .[0].updated_at' <<<"$row")
    approval=$(jq -er '.[0].approved_at | select(type=="string" and length>0)' <<<"$row")
    payload=$(jq -nc --arg a "$pilot_qa_id" --arg l "$pilot_lab" --arg p "$entry_project" --arg id "$entry_fe" --arg rev "$rev" --arg approved "$approval" --arg why "$correction_reason" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_result_id:$id,_expected_updated_at:$rev,_expected_approved_at:$approved,_reason:$why}')
    request "$pilot_admin_token" "$reopen_rpc" "$(jq --arg a "$pilot_admin_id" '._expected_actor=$a' <<<"$payload")" 403
    request "$pilot_reader_token" "$reopen_rpc" "$(jq --arg a "$pilot_reader_id" '._expected_actor=$a' <<<"$payload")" 403
    request "$analyst_session" "$reopen_rpc" "$(jq --arg a "$analyst_id" '._expected_actor=$a' <<<"$payload")" 403
    request "$admin_token" "$reopen_rpc" "$(jq --arg a "$other_id" --arg l "$other_lab" '._expected_actor=$a | ._expected_lab=$l' <<<"$payload")" 403
    request "$pilot_qa_token" "$reopen_rpc" "$(jq '._reason="  "' <<<"$payload")" 400
    entry_conflict "$pilot_qa_token" "$reopen_rpc" "$(jq '._expected_approved_at="2000-01-01T00:00:00Z"' <<<"$payload")"
    test "$(entry_read "$pilot_qa_token" "id=eq.$entry_fe" | jq -cS .)" = "$(jq -cS . <<<"$row")"
    request "$pilot_qa_token" "$reopen_rpc" "$payload" 204
    verify_entry_readiness 1 0 0 3 2 false false
    entry_conflict "$pilot_qa_token" "$reopen_rpc" "$payload"
    row=$(curl "${H[@]}" --fail -H "Authorization: Bearer $analyst_session" "$api/rest/v1/results?select=id,updated_at,status,entered_by,reviewed_by,approved_by,approved_at,reviewed_at,canonical_value,revision_number,previous_value,revision_reason&id=eq.$entry_fe")
    rev=$(jq -er --arg a "$analyst_id" --arg old "$rev" --arg why "$correction_reason" 'select(length==1 and (.[0] | .status=="draft" and .entered_by==$a and .canonical_value==0.4 and .reviewed_by==null and .reviewed_at==null and .approved_by==null and .approved_at==null and .revision_number==1 and .previous_value=="0.4" and .revision_reason==$why and .updated_at!=$old)) | .[0].updated_at' <<<"$row")
    curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_qa_token" "$api/rest/v1/samples?select=id,status&id=eq.$entry_sample" | jq -e --arg id "$entry_sample" '.==[{id:$id,status:"in_progress"}]' >/dev/null
    request "$pilot_admin_token" rest/v1/rpc/release_project_for_actor "$(jq -nc --arg a "$pilot_admin_id" --arg l "$pilot_lab" --arg p "$entry_project" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_release_notes:"Must not release while correction is pending"}')" 400
    payload=$(jq -nc --arg a "$analyst_id" --arg l "$pilot_lab" --arg p "$entry_project" --arg id "$entry_fe" --arg rev "$rev" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_updates:[{id:$id,expectedUpdatedAt:$rev,patch:{entered_value:"0.5",canonical_value:0.5,entered_unit:"mg/L",canonical_unit:"mg/L",is_below_mdl:false}}]}')
    # A saved measurement cannot be changed until a fresh reason is supplied.
    request "$analyst_session" rest/v1/rpc/save_draft_results_for_actor "$payload" 400
    jq -e '.code=="23514"' "$work/response.json" >/dev/null
    test "$(entry_read "$analyst_session" "id=eq.$entry_fe" | jq -er '.[0].updated_at')" = "$rev"
    payload=$(jq -ce --arg why "$correction_reason" '._updates[0].patch.draft_edit_reason=$why' <<<"$payload")
    request "$analyst_session" rest/v1/rpc/save_draft_results_for_actor "$payload" 200
    jq -e '.==1' "$work/response.json" >/dev/null
    row=$(entry_read "$analyst_session" "id=eq.$entry_fe")
    item=$(jq -ce --arg a "$analyst_id" --arg rev "$rev" 'select(length==1 and (.[0] | .status=="draft" and .entered_by==$a and .canonical_value==0.5 and .entered_value=="0.5" and .updated_at!=$rev)) | .[0] | {id,expectedUpdatedAt:.updated_at}' <<<"$row")
    payload=$(jq -nc --arg a "$analyst_id" --arg l "$pilot_lab" --arg p "$entry_project" --argjson i "$item" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_department_id:"f4700000-0000-4000-8000-000000000011",_items:[$i]}')
    request "$analyst_session" rest/v1/rpc/submit_draft_results_for_actor "$payload" 200
    jq -e '.==1' "$work/response.json" >/dev/null
    for review in pending_review reviewed; do
      local session reviewer next_status
      if [ "$review" = pending_review ]; then session=$pilot_reader_token; reviewer=$pilot_reader_id; next_status=reviewed; else session=$pilot_qa_token; reviewer=$pilot_qa_id; next_status=approved; fi
      row=$(entry_read "$session" "id=eq.$entry_fe")
      item=$(jq -ce --arg s "$review" 'select(length==1 and .[0].status==$s and .[0].canonical_value==0.5) | .[0] | {id,expectedUpdatedAt:.updated_at}' <<<"$row")
      payload=$(jq -nc --arg a "$reviewer" --arg l "$pilot_lab" --arg p "$entry_project" --arg s "$review" --argjson i "$item" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_stage:$s,_action:"approve",_items:[$i]}')
      request "$session" rest/v1/rpc/transition_review_results_for_actor "$payload" 200
      jq -e '.==1' "$work/response.json" >/dev/null
      entry_read "$session" "id=eq.$entry_fe" | jq -e --arg s "$next_status" --arg a "$analyst_id" --arg r "$pilot_reader_id" --arg q "$pilot_qa_id" 'length==1 and (.[0] | .status==$s and .canonical_value==0.5 and .entered_by==$a and .reviewed_by==$r and (if $s=="approved" then .approved_by==$q else .approved_by==null end))' >/dev/null
    done
    printf 'Authenticated approved-result correction: separate QA reopen, original analyst, independent re-review, release block and new approval verified.\n'
  }
