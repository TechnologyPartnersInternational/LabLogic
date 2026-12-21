  # SET-04: exercise the same authenticated profile/role reads as useAuth, not
  # just privileged role counts or a manually constructed JWT claim.
  verify_pilot_session() {
    local token=$1 actor=$2 org=$3 role=$4 departments=$5
    curl "${H[@]}" --fail -H "Authorization: Bearer $token" "$api/auth/v1/user" | jq -e --arg a "$actor" '.id==$a' >/dev/null
    curl "${H[@]}" --fail -H "Authorization: Bearer $token" "$api/rest/v1/profiles?select=id,organization_id&id=eq.$actor" | jq -e --arg a "$actor" --arg l "$org" '.==[{id:$a,organization_id:$l}]' >/dev/null
    curl "${H[@]}" --fail -H "Authorization: Bearer $token" "$api/rest/v1/user_roles?select=role,lab_section,department_id,organization_id&user_id=eq.$actor" | jq -e --arg l "$org" --arg role "$role" --argjson depts "$departments" '
      length==($depts|length) and all(.[]; .role==$role and .organization_id==$l)
      and (map(.department_id)|sort)==($depts|sort)
    ' >/dev/null
  }
  verify_pilot_session "$pilot_qa_token" "$pilot_qa_id" "$pilot_lab" qa_officer '[null]'
  verify_pilot_session "$pilot_admin_token" "$pilot_admin_id" "$pilot_lab" admin '[null]'
  verify_pilot_session "$pilot_reader_token" "$pilot_reader_id" "$pilot_lab" lab_supervisor '["f4700000-0000-4000-8000-000000000010","f4700000-0000-4000-8000-000000000011","f4700000-0000-4000-8000-000000000012"]'
  source scripts/ci-local-pilot-inbox.sh
  local item role dept cfg name unit email actor token order_body denied_dept actor_lab other_dept
  other_dept=$("${db[@]}" psql "${psql_args[@]}" -c "SELECT d.id FROM public.departments d JOIN public.organizations o ON o.id=d.organization_id WHERE o.id='$other_lab' AND o.slug='ci-laboratory' AND d.slug='wet-chemistry' AND d.is_active")
  [[ "$other_dept" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
  verify_pilot_session "$admin_token" "$other_id" "$other_lab" admin '[null]'
  source scripts/ci-local-pilot-entry.sh
  for item in 'wet_chemistry_analyst|010|050|Calcium|mg/L' 'instrumentation_analyst|011|051|Iron|mg/L' 'microbiology_analyst|012|052|Total coliform|CFU/100mL' 'wet_chemistry_analyst|other|||'; do
    IFS='|' read -r role dept cfg name unit <<<"$item"
    actor_lab="$pilot_lab"
    if [ "$dept" = other ]; then
      actor_lab="$other_lab"; dept="$other_dept"; email=ci-pilot-other-analyst@lablogic.test
    else
      dept="f4700000-0000-4000-8000-000000000$dept"
      cfg="f4700000-0000-4000-8000-000000000$cfg"
      email="ci-pilot-$role@lablogic.test"
    fi
    printf 'Creating synthetic %s session and verifying assigned role.\n' "$role"
    actor=$(curl "${H[@]}" --fail "$api/auth/v1/signup" --data "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p,data:{full_name:"CI Pilot Analyst"}}')" | jq -er '.user.id // .id')
    [[ "$actor" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
    "${db[@]}" psql "${psql_args[@]}" -v a="$actor" -v e="$email" -v lab="$actor_lab" -v role="$role" -v dept="$dept" <<'SQL' >/dev/null
BEGIN;
UPDATE public.profiles SET organization_id=:'lab'::uuid,full_name='CI Pilot Analyst'
 WHERE id=:'a'::uuid AND organization_id IS NULL AND EXISTS (SELECT 1 FROM auth.users WHERE id=:'a'::uuid AND email=:'e');
INSERT INTO public.user_roles(user_id,role,organization_id,department_id)
 SELECT p.id,:'role'::public.lab_role,p.organization_id,d.id FROM public.profiles p JOIN public.departments d ON d.organization_id=p.organization_id
 WHERE p.id=:'a'::uuid AND p.organization_id=:'lab'::uuid AND d.id=:'dept'::uuid;
COMMIT;
SQL
    printf 'Synthetic %s signup and role assignment completed; authenticating.\n' "$role"
    token=$(login "$email" "$password")
    verify_pilot_session "$token" "$actor" "$actor_lab" "$role" "$(jq -nc --arg d "$dept" '[$d]')"
    order_body=$(jq -nc --arg a "$actor" --arg l "$actor_lab" --arg p "$pilot_project" --arg d "$dept" '{_expected_actor:$a,_expected_lab:$l,_project_id:$p,_department_id:$d}')
    if [ "$actor_lab" = "$other_lab" ]; then
      request "$token" rest/v1/rpc/department_work_order_for_actor "$order_body" 403
      request "$token" rest/v1/rpc/export_released_project_records "$archive_body" 403
      verify_pilot_inbox
      continue
    fi
    request "$token" rest/v1/rpc/department_work_order_for_actor "$order_body" 200
    jq -e --arg a "$actor" --arg l "$actor_lab" --arg p "$pilot_project" --arg d "$dept" --arg c "$cfg" --arg n "$name" --arg u "$unit" '
      .actor_id==$a and .organization_id==$l and .project_id==$p and .department_id==$d
      and (.assignments|length)==1 and (.assignments[0] | .config_id==$c and .parameter_name==$n and .unit==$u and .method_code=="SYN-M" and .lab_id=="SYN-S1"
        and (keys|sort)==(["sample_id","lab_id","field_id","matrix","collection_date","config_id","parameter_name","abbreviation","method_code","unit"]|sort))
    ' "$work/response.json" >/dev/null
    for denied_dept in f4700000-0000-4000-8000-000000000010 f4700000-0000-4000-8000-000000000011 f4700000-0000-4000-8000-000000000012; do
      if [ "$denied_dept" != "$dept" ]; then
        request "$token" rest/v1/rpc/department_work_order_for_actor "$(jq --arg d "$denied_dept" '._department_id=$d' <<<"$order_body")" 403
      fi
    done
    request "$token" rest/v1/rpc/department_work_order_for_actor "$(jq --arg a "$pilot_admin_id" '._expected_actor=$a' <<<"$order_body")" 403
    request "$token" rest/v1/rpc/department_analysis_for_actor "$order_body" 403
    printf 'Synthetic %s authenticated role and work-order checks passed; exercising result entry.\n' "$role"
    verify_entry_as_analyst
  done
  verify_entry_review pending_review "$pilot_reader_token" "$pilot_reader_id" reviewed "$pilot_qa_token" "$pilot_qa_id"
  verify_entry_review reviewed "$pilot_qa_token" "$pilot_qa_id" approved "$pilot_reader_token" "$pilot_reader_id"
  verify_entry_completed
  printf 'Authenticated three-department draft entry, submission, independent review and QA approval verified.\n'
  printf 'Real pilot sign-ins in two laboratories: exact role hydration, own department work order, other department, cross-laboratory and supervisor-only route refusal verified.\n'

