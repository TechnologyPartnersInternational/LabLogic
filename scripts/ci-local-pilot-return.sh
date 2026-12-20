  # E2E-02: two real returns of the same result, using the separate authenticated
  # supervisor, QA and analyst sessions. The final value remains 40 mg/L.
  verify_entry_return_loop() {
    local stage session reviewer unauthorized_session unauthorized_actor old_value new_value reason note
    local row rev item payload feedback inbox
    for stage in pending_review reviewed; do
      if [ "$stage" = pending_review ]; then
        session=$pilot_reader_token; reviewer=$pilot_reader_id
        unauthorized_session=$pilot_qa_token; unauthorized_actor=$pilot_qa_id
        old_value=38; new_value=39; reason='Supervisor: check authenticated transcription'; note='Authenticated transcription checked'
      else
        session=$pilot_qa_token; reviewer=$pilot_qa_id
        unauthorized_session=$pilot_reader_token; unauthorized_actor=$pilot_reader_id
        old_value=39; new_value=40; reason='QA: confirm authenticated repeat'; note='Authenticated repeat confirmed'
        row=$(entry_read "$pilot_reader_token" "id=eq.$entry_result")
        item=$(jq -ce 'select(length==1 and .[0].status=="pending_review" and .[0].canonical_value==39) | .[0] | {id,expectedUpdatedAt:.updated_at}' <<<"$row")
        payload=$(jq -nc --arg a "$pilot_reader_id" --arg l "$pilot_lab" --arg p "$entry_project" --argjson i "$item" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_stage:"pending_review",_action:"approve",_items:[$i]}')
        request "$pilot_reader_token" rest/v1/rpc/transition_review_results_for_actor "$payload" 200
        jq -e '.==1' "$work/response.json" >/dev/null
      fi
      row=$(entry_read "$session" "id=eq.$entry_result")
      item=$(jq -ce --arg s "$stage" --argjson v "$old_value" --arg why "$reason" 'select(length==1 and .[0].status==$s and .[0].canonical_value==$v) | .[0] | {id,expectedUpdatedAt:.updated_at,reason:$why}' <<<"$row")
      payload=$(jq -nc --arg a "$reviewer" --arg l "$pilot_lab" --arg p "$entry_project" --arg s "$stage" --argjson i "$item" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_stage:$s,_action:"reject",_items:[$i]}')
      request "$unauthorized_session" rest/v1/rpc/transition_review_results_for_actor "$(jq --arg a "$unauthorized_actor" '._expected_actor=$a' <<<"$payload")" 403
      request "$session" rest/v1/rpc/transition_review_results_for_actor "$(jq '._items[0].reason="  "' <<<"$payload")" 400
      test "$(entry_read "$session" "id=eq.$entry_result" | jq -cS .)" = "$(jq -cS . <<<"$row")"
      request "$session" rest/v1/rpc/transition_review_results_for_actor "$payload" 200
      jq -e '.==1' "$work/response.json" >/dev/null
      entry_conflict "$session" rest/v1/rpc/transition_review_results_for_actor "$payload"
      row=$(curl "${H[@]}" --fail -H "Authorization: Bearer $token" "$api/rest/v1/results?select=id,updated_at,status,canonical_value,entered_by,reviewed_by,approved_by,rejected_by,rejection_reason&id=eq.$entry_result")
      rev=$(jq -er --arg a "$actor" --arg r "$reviewer" --arg why "$reason" --argjson v "$old_value" 'select(length==1 and (.[0] | .status=="draft" and .canonical_value==$v and .entered_by==$a and .reviewed_by==null and .approved_by==null and .rejected_by==$r and .rejection_reason==$why)) | .[0].updated_at' <<<"$row")
      inbox=$(curl "${H[@]}" --fail -H "Authorization: Bearer $token" "$api/rest/v1/notifications?select=user_id,organization_id,source_user_id,title,message,type,entity_id,link&entity_id=eq.$entry_result")
      jq -e --arg a "$actor" --arg l "$pilot_lab" --arg r "$reviewer" --arg why "$reason" --arg id "$entry_result" '
        all(.[]; .user_id==$a and .organization_id==$l and .entity_id==$id)
        and ([.[] | select(.source_user_id==$r and .title=="Result returned for correction" and .type=="error" and .link=="/results" and (.message|contains($why)))]|length)==1
      ' <<<"$inbox" >/dev/null
      payload=$(jq -nc --arg a "$actor" --arg l "$pilot_lab" --arg p "$entry_project" --arg id "$entry_result" --arg rev "$rev" --arg v "$new_value" --arg u "$unit" --arg note "$note" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_updates:[{id:$id,expectedUpdatedAt:$rev,patch:{entered_value:$v,canonical_value:($v|tonumber),entered_unit:$u,canonical_unit:$u,is_below_mdl:false,analyst_notes:$note}}]}')
      # A saved measurement cannot be changed until a fresh reason is supplied.
      request "$token" rest/v1/rpc/save_draft_results_for_actor "$payload" 400
      jq -e '.code=="23514"' "$work/response.json" >/dev/null
      test "$(entry_read "$token" "id=eq.$entry_result" | jq -er '.[0].updated_at')" = "$rev"
      payload=$(jq -ce --arg why "$note" '._updates[0].patch.draft_edit_reason=$why' <<<"$payload")
      request "$token" rest/v1/rpc/save_draft_results_for_actor "$payload" 200
      jq -e '.==1' "$work/response.json" >/dev/null
      row=$(entry_read "$token" "id=eq.$entry_result")
      item=$(jq -ce --arg a "$actor" --arg v "$new_value" --arg rev "$rev" 'select(length==1 and (.[0] | .status=="draft" and .entered_by==$a and .entered_value==$v and .canonical_value==($v|tonumber) and .updated_at!=$rev)) | .[0] | {id,expectedUpdatedAt:.updated_at}' <<<"$row")
      payload=$(jq -nc --arg a "$actor" --arg l "$pilot_lab" --arg p "$entry_project" --arg d "$dept" --argjson i "$item" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_department_id:$d,_items:[$i]}')
      request "$token" rest/v1/rpc/submit_draft_results_for_actor "$payload" 200
      jq -e '.==1' "$work/response.json" >/dev/null
    done
    row=$(entry_read "$token" "id=eq.$entry_result")
    rev=$(jq -er 'select(length==1 and .[0].status=="pending_review" and .[0].canonical_value==40) | .[0].updated_at' <<<"$row")
    feedback=$(jq -nc --arg a "$actor" --arg l "$pilot_lab" --arg p "$entry_project" --arg id "$entry_result" --arg rev "$rev" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_result_id:$id,_expected_updated_at:$rev}')
    request "$admin_token" rest/v1/rpc/result_feedback_history_for_actor "$(jq --arg a "$other_id" --arg l "$other_lab" '._expected_actor=$a | ._expected_lab=$l' <<<"$feedback")" 403
    request "$token" rest/v1/rpc/result_feedback_history_for_actor "$feedback" 200
    jq -e --arg a "$actor" --arg l "$pilot_lab" --arg id "$entry_result" --arg rev "$rev" --arg r "$pilot_reader_id" --arg q "$pilot_qa_id" '
      length==6 and ([.[].id]|unique|length)==6 and all(.[]; .organization_id==$l and .result_id==$id and .result_updated_at==$rev)
      and ([.[] | select(.event_kind=="rejected") | {actor_id,from_status,to_status,reason}]|sort_by(.from_status))==[
        {actor_id:$r,from_status:"pending_review",to_status:"draft",reason:"Supervisor: check authenticated transcription"},
        {actor_id:$q,from_status:"reviewed",to_status:"draft",reason:"QA: confirm authenticated repeat"}]
      and ([.[] | select(.event_kind=="note_saved" or .event_kind=="resubmitted") | {actor_id,event_kind,analyst_note}]|sort_by(.event_kind,.analyst_note))==([
        {actor_id:$a,event_kind:"note_saved",analyst_note:"Authenticated transcription checked"},
        {actor_id:$a,event_kind:"note_saved",analyst_note:"Authenticated repeat confirmed"},
        {actor_id:$a,event_kind:"resubmitted",analyst_note:"Authenticated transcription checked"},
        {actor_id:$a,event_kind:"resubmitted",analyst_note:"Authenticated repeat confirmed"}]|sort_by(.event_kind,.analyst_note))
    ' "$work/response.json" >/dev/null
    printf 'Authenticated supervisor and QA returns, analyst corrections, feedback history and recipient-scoped notifications verified.\n'
  }
