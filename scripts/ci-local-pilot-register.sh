  # Use the browser's authenticated creation/registration routes. Preserve a
  # deterministic project identity for the restore rehearsal, but let the
  # registration RPC generate the real sample and result IDs.
  local entry_project=f4800000-0000-4000-8000-000000000005
  local entry_sample entry_result entry_revision entry_payload entry_item entry_value wrong_result wrong_revision conflict_code
  local entry_rows review_items review_body setup_project setup_registration registration_rows sample_rows
  local entry_ca entry_fe entry_tc collection_date
  collection_date=$(date -u +%F)
  setup_project=$(jq -nc --arg p "$entry_project" --arg l "$pilot_lab" --arg a "$pilot_admin_id" '{id:$p,code:"SYN-HTTP",title:"Synthetic authenticated entry",client_id:"f4700000-0000-4000-8000-000000000004",organization_id:$l,created_by:$a}')
  request "$pilot_qa_token" rest/v1/projects "$setup_project" 403
  request "$admin_token" rest/v1/projects "$setup_project" 403
  request "$pilot_admin_token" rest/v1/projects "$setup_project" 201
  curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_admin_token" "$api/rest/v1/projects?select=id,status,created_by,organization_id&id=eq.$entry_project" | jq -e --arg p "$entry_project" --arg l "$pilot_lab" --arg a "$pilot_admin_id" '.==[{id:$p,status:"active",created_by:$a,organization_id:$l}]' >/dev/null
  verify_entry_readiness 0 0 0 0 0 false false
  setup_registration=$(jq -nc --arg p "$entry_project" --arg l "$pilot_lab" --arg a "$pilot_admin_id" --arg date "$collection_date" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_samples:[{project_id:$p,sample_id:"SYN-HTTP-001",field_id:"SYN-FIELD-1",matrix:"surface_water",collection_date:$date,sample_type:"grab",container_count:1}],_config_ids:["f4700000-0000-4000-8000-000000000050","f4700000-0000-4000-8000-000000000051","f4700000-0000-4000-8000-000000000052"]}')
  request "$pilot_qa_token" rest/v1/rpc/register_samples_with_tests "$(jq --arg a "$pilot_qa_id" '._expected_actor=$a' <<<"$setup_registration")" 403
  request "$admin_token" rest/v1/rpc/register_samples_with_tests "$(jq --arg a "$other_id" --arg l "$other_lab" '._expected_actor=$a | ._expected_lab=$l' <<<"$setup_registration")" 403
  request "$pilot_admin_token" rest/v1/rpc/register_samples_with_tests "$(jq '._config_ids[2]="f4800000-0000-4000-8000-000000000099"' <<<"$setup_registration")" 400
  sample_rows=$(curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_admin_token" "$api/rest/v1/samples?select=id,project_id,organization_id,created_by,sample_id,field_id,matrix,collection_date&project_id=eq.$entry_project")
  jq -e '.==[]' <<<"$sample_rows" >/dev/null
  request "$pilot_admin_token" rest/v1/rpc/register_samples_with_tests "$setup_registration" 200
  jq -e '.==1' "$work/response.json" >/dev/null
  sample_rows=$(curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_admin_token" "$api/rest/v1/samples?select=id,project_id,organization_id,created_by,sample_id,field_id,matrix,collection_date&project_id=eq.$entry_project")
  entry_sample=$(jq -er --arg p "$entry_project" --arg l "$pilot_lab" --arg a "$pilot_admin_id" --arg date "$collection_date" 'select(length==1 and (.[0] | .project_id==$p and .organization_id==$l and .created_by==$a and .sample_id=="SYN-HTTP-001" and .field_id=="SYN-FIELD-1" and .matrix=="surface_water" and .collection_date==$date)) | .[0].id' <<<"$sample_rows")
  [[ "$entry_sample" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  registration_rows=$(curl "${H[@]}" --fail -H "Authorization: Bearer $pilot_admin_token" "$api/rest/v1/results?select=id,parameter_config_id,sample_id,organization_id,entered_by,status,entered_value,canonical_value,is_calculated&sample_id=eq.$entry_sample&order=parameter_config_id")
  jq -e --arg s "$entry_sample" --arg l "$pilot_lab" --arg a "$pilot_admin_id" '
    length==3 and ([.[].id]|unique|length)==3 and
    ([.[].parameter_config_id]==["f4700000-0000-4000-8000-000000000050","f4700000-0000-4000-8000-000000000051","f4700000-0000-4000-8000-000000000052"]) and
    all(.[]; .sample_id==$s and .organization_id==$l and .entered_by==$a and .status=="draft" and .entered_value==null and .canonical_value==null and .is_calculated==false)
  ' <<<"$registration_rows" >/dev/null
  entry_ca=$(jq -er '.[0].id' <<<"$registration_rows")
  entry_fe=$(jq -er '.[1].id' <<<"$registration_rows")
  entry_tc=$(jq -er '.[2].id' <<<"$registration_rows")
  for entry_result in "$entry_ca" "$entry_fe" "$entry_tc"; do
    [[ "$entry_result" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  done
  verify_entry_readiness 1 0 0 3 0 false false
  printf 'Authenticated project creation and atomic matrix-specific sample registration verified.\n'
