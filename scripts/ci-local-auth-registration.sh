#!/usr/bin/env bash
# Exercise the browser registration RPC and authentication boundaries on a disposable CI stack.
set -Eeuo pipefail
set +x
umask 077
trap 'rc=$?; printf "Local registration verification failed at line %s (exit %s)\n" "$LINENO" "$rc" >&2; exit "$rc"' ERR
test "${GITHUB_ACTIONS:-}" = true
status=$(supabase status -o json)
api=$(jq -er '.API_URL' <<<"$status")
key=$(jq -er '.ANON_KEY // .PUBLISHABLE_KEY' <<<"$status")
[[ "$api" =~ ^http://(127\.0\.0\.1|localhost):[0-9]+$ ]]
test "$TEST_EMAIL" = ci-admin@lablogic.test
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
H=(-sS --max-time 30 -H "apikey: $key" -H 'Content-Type: application/json')
credentials() { jq -nc --arg e "$1" --arg p "$2" '{email:$e,password:$p}'; }
post() { curl "${H[@]}" --fail --data "$2" "$api/$1"; }
get() { curl "${H[@]}" --fail -H "Authorization: Bearer $1" "$api/rest/v1/$2"; }
login() { post 'auth/v1/token?grant_type=password' "$(credentials "$1" "$2")"; }
# Direct provider request (not the UI): approved 15-character minimum is enforced locally.
http=$(curl "${H[@]}" --output "$work/short-password.json" --write-out '%{http_code}' --data "$(credentials ci-short-password@lablogic.test 'Abcd-23456789!')" "$api/auth/v1/signup")
[[ "$http" = 400 || "$http" = 422 ]]
jq -e '(.error_code // .code)=="weak_password" and (has("access_token")|not)' "$work/short-password.json" >/dev/null
printf 'AUTH-04: isolated provider rejects a non-common 14-character signup password.\n'
# Register using exactly the authenticated RPC called by RegisterLab, not the legacy RPC.
founder=$(post auth/v1/signup "$(credentials "$TEST_EMAIL" "$TEST_PASSWORD" | jq '. + {data:{full_name:"CI Admin"}}')")
actor=$(jq -er '.user.id // .id' <<<"$founder")
[[ "$actor" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
token=$(login "$TEST_EMAIL" "$TEST_PASSWORD" | jq -er '.access_token | select(type=="string" and length>0)')
get "$token" "profiles?select=id,organization_id&id=eq.$actor" | jq -e --arg a "$actor" '.==[{id:$a,organization_id:null}]' >/dev/null
# A signed-in direct API caller must not bypass the same provider minimum.
http=$(curl "${H[@]}" -X PUT -H "Authorization: Bearer $token" --output "$work/short-replacement.json" --write-out '%{http_code}' --data '{"password":"Abcd-23456789!"}' "$api/auth/v1/user")
[[ "$http" = 400 || "$http" = 422 ]]
jq -e '(.error_code // .code)=="weak_password" and (has("access_token")|not)' "$work/short-replacement.json" >/dev/null
token=$(login "$TEST_EMAIL" "$TEST_PASSWORD" | jq -er '.access_token | select(type=="string" and length>0)')
printf 'AUTH-04: isolated provider rejects a short password change; previous credential remains valid.\n'
payload=$(jq -nc --arg a "$actor" '{_user_id:$a,_org_name:"CI Laboratory",_org_slug:"ci-laboratory",_packs:["environmental"],_departments:[{name:"Wet Chemistry",slug:"wet-chemistry",icon:"beaker",analyte_groups:[{key:"physico_chemical",label:"Physico-Chemical"}]}]}')
lab=$(curl "${H[@]}" --fail -H "Authorization: Bearer $token" --data "$payload" "$api/rest/v1/rpc/register_laboratory_workspace" | jq -er '.')
[[ "$lab" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
# A fresh password sign-in must see the committed membership, administrator and starter data.
token=$(login "$TEST_EMAIL" "$TEST_PASSWORD" | jq -er '.access_token | select(type=="string" and length>0)')
get "$token" "profiles?select=id,organization_id&id=eq.$actor" | jq -e --arg a "$actor" --arg l "$lab" '.==[{id:$a,organization_id:$l}]' >/dev/null
get "$token" "user_roles?select=role,organization_id&user_id=eq.$actor" | jq -e --arg l "$lab" '.==[{role:"admin",organization_id:$l}]' >/dev/null
get "$token" "departments?select=name,slug,organization_id&organization_id=eq.$lab" | jq -e --arg l "$lab" '.==[{name:"Wet Chemistry",slug:"wet-chemistry",organization_id:$l}]' >/dev/null
get "$token" "lab_settings?select=setting_key,setting_value&organization_id=eq.$lab&setting_key=eq.lab_type" | jq -e '.==[{setting_key:"lab_type",setting_value:"environmental"}]' >/dev/null
get "$token" "lab_starter_packs?select=pack_id&organization_id=eq.$lab" | jq -e 'any(.[]; .pack_id=="environmental")' >/dev/null
get "$token" "lab_matrices?select=code&organization_id=eq.$lab" | jq -e 'length>0' >/dev/null
# Known and unknown users must receive the same credential refusal; never log bodies.
for email in "$TEST_EMAIL" ci-nonexistent@lablogic.test; do
  http=$(curl "${H[@]}" --output "$work/refusal.json" --write-out '%{http_code}' --data "$(credentials "$email" 'ci-wrong-only-Password-99')" "$api/auth/v1/token?grant_type=password")
  test "$http" = 400
  jq -e '(.error_code // .code)=="invalid_credentials" and (has("access_token")|not)' "$work/refusal.json" >/dev/null
done
# Auth account creation alone must not grant access to the laboratory just created.
outsider_email=ci-unconfigured@lablogic.test
outsider=$(post auth/v1/signup "$(credentials "$outsider_email" "$TEST_PASSWORD")")
outsider_id=$(jq -er '.user.id // .id' <<<"$outsider")
[[ "$outsider_id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
outsider_token=$(login "$outsider_email" "$TEST_PASSWORD" | jq -er '.access_token | select(type=="string" and length>0)')
get "$outsider_token" "profiles?select=id,organization_id&id=eq.$outsider_id" | jq -e --arg a "$outsider_id" '.==[{id:$a,organization_id:null}]' >/dev/null
get "$outsider_token" "profiles?select=id&id=eq.$actor" | jq -e '.==[]' >/dev/null
get "$outsider_token" "user_roles?select=role&user_id=eq.$outsider_id" | jq -e '.==[]' >/dev/null
for table in departments lab_settings lab_starter_packs lab_matrices; do
  get "$outsider_token" "$table?select=organization_id&organization_id=eq.$lab" | jq -e '.==[]' >/dev/null
done
printf 'Authenticated atomic laboratory registration, credential refusal parity and unconfigured-account tenant isolation verified.\n'

# Synthetic local offboarding through the same authenticated application RPC.
staff_email=ci-offboard@lablogic.test
staff=$(post auth/v1/signup "$(credentials "$staff_email" "$TEST_PASSWORD")")
staff_id=$(jq -er '.user.id // .id' <<<"$staff")
staff_token=$(login "$staff_email" "$TEST_PASSWORD" | jq -er '.access_token')
invitation_token=ci-local-offboarding-test-only
invite=$(jq -nc --arg e "$staff_email" --arg t "$invitation_token" --arg a "$actor" --arg l "$lab" '{email:$e,token:$t,invited_by:$a,organization_id:$l,roles:[{role:"qa_officer"}],expires_at:"2099-01-01T00:00:00Z"}')
curl "${H[@]}" --fail -H "Authorization: Bearer $token" --data "$invite" "$api/rest/v1/pending_invitations" >/dev/null
payload=$(jq -nc --arg t "$invitation_token" --arg u "$staff_id" '{_token:$t,_user_id:$u}')
curl "${H[@]}" --fail -H "Authorization: Bearer $staff_token" --data "$payload" "$api/rest/v1/rpc/accept_invitation" | jq -e '.==true' >/dev/null
old_session=$(login "$staff_email" "$TEST_PASSWORD")
old_token=$(jq -er '.access_token' <<<"$old_session")
old_refresh=$(jq -er '.refresh_token' <<<"$old_session")
get "$old_token" "departments?select=id&organization_id=eq.$lab" | jq -e 'length>0' >/dev/null
payload=$(jq -nc --arg a "$actor" --arg l "$lab" --arg s "$staff_id" '{_expected_actor:$a,_expected_lab:$l,_staff_id:$s,_reason:"Synthetic staff departure"}')
curl "${H[@]}" --fail -H "Authorization: Bearer $token" --data "$payload" "$api/rest/v1/rpc/deactivate_laboratory_staff" | jq -e 'type=="string" and length>0' >/dev/null
get "$old_token" "departments?select=id&organization_id=eq.$lab" | jq -e '.==[]' >/dev/null
get "$token" "profiles?select=id,organization_id,deactivated_at,deactivated_by&id=eq.$staff_id" | jq -e --arg a "$actor" --arg l "$lab" 'length==1 and .[0].deactivated_at!=null and .[0].deactivated_by==$a and .[0].organization_id==$l' >/dev/null
http=$(curl "${H[@]}" --output "$work/offboard.json" --write-out '%{http_code}' --data "$(credentials "$staff_email" "$TEST_PASSWORD")" "$api/auth/v1/token?grant_type=password")
[[ "$http" =~ ^[45][0-9][0-9]$ ]]
jq -e 'has("access_token")|not' "$work/offboard.json" >/dev/null
http=$(curl "${H[@]}" --output "$work/offboard.json" --write-out '%{http_code}' --data "$(jq -nc --arg r "$old_refresh" '{refresh_token:$r}')" "$api/auth/v1/token?grant_type=refresh_token")
[[ "$http" =~ ^[45][0-9][0-9]$ ]]
jq -e 'has("access_token")|not' "$work/offboard.json" >/dev/null
login "$TEST_EMAIL" "$TEST_PASSWORD" | jq -e '.access_token|type=="string"' >/dev/null
printf 'Deactivated staff cannot sign in or refresh tokens; prior JWT cannot read laboratory data; staff identity and remaining administrator retained.\n'

# #12: real HTTP invitation acceptance for both existing and new accounts.
# The disposable local stack never calls an external mail provider.
department=$(get "$token" "departments?select=id&organization_id=eq.$lab&slug=eq.wet-chemistry" | jq -er 'if length==1 then .[0].id else error("expected department") end')
reserve_invitation() {
  local mail="$1" ticket="$2"
  local data
  data=$(jq -nc --arg e "$mail" --arg t "$ticket" --arg a "$actor" --arg l "$lab" --arg d "$department" '{email:$e,token:$t,invited_by:$a,organization_id:$l,roles:[{role:"wet_chemistry_analyst",department_id:$d,lab_section:"wet_chemistry"}]}')
  curl "${H[@]}" --fail -H "Authorization: Bearer $token" -H 'Prefer: return=representation' --data "$data" "$api/rest/v1/pending_invitations" | jq -er 'if length==1 then .[0].id else error("expected invitation") end'
}
invite_context() {
  curl "${H[@]}" --fail --data "$(jq -nc --arg t "$1" --arg s "$2" '{_token:$t,_slug:$s}')" "$api/rest/v1/rpc/get_invitation_context"
}
accept_invitation_http() {
  curl "${H[@]}" --fail -H "Authorization: Bearer $1" --data "$(jq -nc --arg t "$2" --arg u "$3" '{_token:$t,_user_id:$u}')" "$api/rest/v1/rpc/accept_invitation"
}
verify_invited_account() {
  local jwt="$1" id="$2"
  get "$jwt" "profiles?select=id,organization_id&id=eq.$id" | jq -e --arg u "$id" --arg l "$lab" '.==[{id:$u,organization_id:$l}]' >/dev/null
  get "$jwt" "user_roles?select=role,department_id,organization_id&user_id=eq.$id" | jq -e --arg d "$department" --arg l "$lab" '.==[{role:"wet_chemistry_analyst",department_id:$d,organization_id:$l}]' >/dev/null
}
existing_ticket=ci-local-existing-invitation-only
reserve_invitation "$outsider_email" "$existing_ticket" >/dev/null
invite_context "$existing_ticket" ci-laboratory | jq -e --arg e "$outsider_email" --arg d "$department" 'length==1 and .[0].email==$e and .[0].name=="CI Laboratory" and .[0].roles[0].department_id==$d and .[0].roles[0].department_name=="Wet Chemistry"' >/dev/null
invite_context "$existing_ticket" wrong-laboratory | jq -e '.==[]' >/dev/null
outsider_token=$(login "$outsider_email" "$TEST_PASSWORD" | jq -er '.access_token')
accept_invitation_http "$outsider_token" "$existing_ticket" "$outsider_id" | jq -e '.==true' >/dev/null
accept_invitation_http "$outsider_token" "$existing_ticket" "$outsider_id" | jq -e '.==false' >/dev/null
invite_context "$existing_ticket" ci-laboratory | jq -e '.==[]' >/dev/null
verify_invited_account "$(login "$outsider_email" "$TEST_PASSWORD" | jq -er '.access_token')" "$outsider_id"
new_email=ci-invited-new@lablogic.test
new_ticket=ci-local-new-invitation-only
cancel_ticket=ci-local-cancelled-invitation-only
cancel_id=$(reserve_invitation "$new_email" "$cancel_ticket")
invite_context "$cancel_ticket" ci-laboratory | jq -e 'length==1' >/dev/null
curl "${H[@]}" --fail -X DELETE -H "Authorization: Bearer $token" -H 'Prefer: return=representation' "$api/rest/v1/pending_invitations?organization_id=eq.$lab&id=eq.$cancel_id&accepted_at=is.null" | jq -e --arg id "$cancel_id" 'length==1 and .[0].id==$id' >/dev/null
invite_context "$cancel_ticket" ci-laboratory | jq -e '.==[]' >/dev/null
# Explicitly aged invitation, synthetic and confined to this local stack.
expired_ticket=ci-local-expired-invitation-only
expired_id=$(reserve_invitation "$new_email" "$expired_ticket")
curl "${H[@]}" --fail -X PATCH -H "Authorization: Bearer $token" -H 'Prefer: return=representation' --data '{"expires_at":"2000-01-01T00:00:00Z"}' "$api/rest/v1/pending_invitations?organization_id=eq.$lab&id=eq.$expired_id&accepted_at=is.null" | jq -e --arg id "$expired_id" 'length==1 and .[0].id==$id' >/dev/null
invite_context "$expired_ticket" ci-laboratory | jq -e '.==[]' >/dev/null
reserve_invitation "$new_email" "$new_ticket" >/dev/null
new_account=$(post auth/v1/signup "$(credentials "$new_email" "$TEST_PASSWORD")")
new_id=$(jq -er '.user.id // .id' <<<"$new_account")
new_jwt=$(login "$new_email" "$TEST_PASSWORD" | jq -er '.access_token')
accept_invitation_http "$new_jwt" "$cancel_ticket" "$new_id" | jq -e '.==false' >/dev/null
accept_invitation_http "$new_jwt" "$expired_ticket" "$new_id" | jq -e '.==false' >/dev/null
get "$new_jwt" "profiles?select=id,organization_id&id=eq.$new_id" | jq -e --arg u "$new_id" '.==[{id:$u,organization_id:null}]' >/dev/null
accept_invitation_http "$new_jwt" "$new_ticket" "$new_id" | jq -e '.==true' >/dev/null
verify_invited_account "$(login "$new_email" "$TEST_PASSWORD" | jq -er '.access_token')" "$new_id"
printf 'Real local new/existing account invitation acceptance, exact role and department, wrong slug, used and cancelled link refusal verified.\n'
