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
# Register using exactly the authenticated RPC called by RegisterLab, not the legacy RPC.
founder=$(post auth/v1/signup "$(credentials "$TEST_EMAIL" "$TEST_PASSWORD" | jq '. + {data:{full_name:"CI Admin"}}')")
actor=$(jq -er '.user.id // .id' <<<"$founder")
[[ "$actor" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
token=$(login "$TEST_EMAIL" "$TEST_PASSWORD" | jq -er '.access_token | select(type=="string" and length>0)')
get "$token" "profiles?select=id,organization_id&id=eq.$actor" | jq -e --arg a "$actor" '.==[{id:$a,organization_id:null}]' >/dev/null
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
