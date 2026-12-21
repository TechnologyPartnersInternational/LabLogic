check_entry_notice() {
  local session=$1 recipient=$2 result_id=$3 expected=$4
  curl "${H[@]}" --fail -H "Authorization: Bearer $session" --get "$api/rest/v1/notifications" \
    --data-urlencode 'select=user_id,organization_id,source_user_id,title,message,type,entity_type,entity_id,link,read,dismissed' \
    --data-urlencode "entity_id=eq.$result_id" --data-urlencode 'entity_type=eq.result' |
    jq -e --arg u "$recipient" --arg l "$pilot_lab" --arg id "$result_id" --argjson expected "$expected" '
      type=="array" and all(.[]; .user_id==$u and .organization_id==$l and .entity_id==$id and .entity_type=="result"
        and .read==false and .dismissed==false and (.message|contains("SYN-HTTP-001")))
      and (group_by([.title,.source_user_id,.type,.link]) | map({title:.[0].title,source_user_id:.[0].source_user_id,type:.[0].type,link:.[0].link,count:length}) | sort_by(.title,.source_user_id,.type,.link))
          ==($expected|sort_by(.title,.source_user_id,.type,.link))' >/dev/null
}
verify_entry_workflow_notifications() {
  local item result_id analyst_role submissions reviews approvals analyst_id analyst_session expected
  for item in "$entry_ca|wet_chemistry_analyst|3|2|1" "$entry_fe|instrumentation_analyst|2|2|2" "$entry_tc|microbiology_analyst|1|1|1"; do
    IFS='|' read -r result_id analyst_role submissions reviews approvals <<<"$item"
    analyst_session=$(login "ci-pilot-$analyst_role@lablogic.test" "$password")
    analyst_id=$(curl "${H[@]}" --fail -H "Authorization: Bearer $analyst_session" "$api/auth/v1/user" | jq -er '.id')
    entry_read "$pilot_qa_token" "id=eq.$result_id" | jq -e --arg a "$analyst_id" 'length==1 and .[0].entered_by==$a' >/dev/null
    expected=$(jq -nc --arg a "$analyst_id" --argjson n "$submissions" '[{title:"Result awaiting review",source_user_id:$a,type:"info",link:"/review",count:$n}]')
    check_entry_notice "$pilot_reader_token" "$pilot_reader_id" "$result_id" "$expected"
    expected=$(jq -nc --arg a "$pilot_reader_id" --argjson n "$reviews" '[{title:"Result awaiting QA approval",source_user_id:$a,type:"info",link:"/review",count:$n}]')
    check_entry_notice "$pilot_qa_token" "$pilot_qa_id" "$result_id" "$expected"
    expected=$(jq -nc --arg a "$pilot_qa_id" --argjson n "$approvals" '[{title:"Result Approved",source_user_id:$a,type:"success",link:"/reports",count:$n}]')
    check_entry_notice "$pilot_admin_token" "$pilot_admin_id" "$result_id" "$expected"
    expected=$(jq -nc --arg r "$pilot_reader_id" --arg q "$pilot_qa_id" --argjson n "$reviews" --argjson m "$approvals" --arg role "$analyst_role" '
      [{title:"Result Reviewed",source_user_id:$r,type:"info",link:"/results",count:$n},
       {title:"Result Approved",source_user_id:$q,type:"success",link:"/results",count:$m}]
      + (if $role=="wet_chemistry_analyst" then
          [{title:"Result returned for correction",source_user_id:$r,type:"error",link:"/results",count:1},
           {title:"Result returned for correction",source_user_id:$q,type:"error",link:"/results",count:1}]
        elif $role=="instrumentation_analyst" then
          [{title:"Result returned for correction",source_user_id:$q,type:"error",link:"/results",count:1}]
        else [] end)')
    check_entry_notice "$analyst_session" "$analyst_id" "$result_id" "$expected"
  done
  # Check recipient isolation through real foreign-laboratory sessions AND the
  # stored rows, so RLS cannot hide a notification accidentally sent abroad.
  local foreign_session
  for foreign_session in "$admin_token" "$(login ci-pilot-other-analyst@lablogic.test "$password")"; do
    curl "${H[@]}" --fail -H "Authorization: Bearer $foreign_session" --get "$api/rest/v1/notifications" \
      --data-urlencode 'select=id' --data-urlencode "entity_id=in.($entry_ca,$entry_fe,$entry_tc)" |
      jq -e '.==[]' >/dev/null
  done
  test "$("${db[@]}" psql "${psql_args[@]}" -v ca="$entry_ca" -v fe="$entry_fe" -v tc="$entry_tc" -v lab="$pilot_lab" <<'SQL'
SELECT count(*) FROM public.notifications n LEFT JOIN public.profiles p ON p.id=n.user_id
 WHERE n.entity_type='result' AND n.entity_id IN (:'ca'::uuid,:'fe'::uuid,:'tc'::uuid)
 AND (n.organization_id IS DISTINCT FROM :'lab'::uuid OR p.organization_id IS DISTINCT FROM :'lab'::uuid);
SQL
)" = 0
  printf 'Authenticated workflow notifications: exact reviewer, QA, administrator and analyst delivery after returns and approved correction; no foreign-laboratory recipients.\n'
}
