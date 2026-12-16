verify_pilot_inbox() {
  local inbox_url="$api/rest/v1/notifications" count_file="$work/inbox.headers" response_file="$work/inbox.json"
  local scope="organization_id=eq.$other_lab&user_id=eq.$actor" target="organization_id=eq.$other_lab&user_id=eq.$other_id"
  local code
  # The other-lab analyst is newly registered and has no workflow assignments.
  test "$("${db[@]}" psql "${psql_args[@]}" -c "SELECT count(*) FROM public.notifications WHERE user_id='$actor'")" = 0
  "${db[@]}" psql "${psql_args[@]}" -v a="$actor" -v l="$other_lab" -v admin="$other_id" <<'SQL' >/dev/null
BEGIN;
INSERT INTO public.notifications(user_id,organization_id,title,message,read,dismissed,source_user_id,link)
 SELECT :'a'::uuid,:'l'::uuid,'CI isolated inbox #8','Synthetic notice '||i,i<=50,false,:'admin'::uuid,'/results'
 FROM generate_series(1,1200) AS g(i);
INSERT INTO public.notifications(id,user_id,organization_id,title,message,read,dismissed,link)
 VALUES ('f8000000-0000-4000-8000-000000000090',:'admin'::uuid,:'l'::uuid,'CI isolated inbox #8','Administrator sentinel',false,false,'/reports');
COMMIT;
SQL
  inbox_count() {
    local session=$1 filter=$2 expected=$3 window=$4
    curl "${H[@]}" --fail -H "Authorization: Bearer $session" -H 'Prefer: count=exact' -D "$count_file" -o "$response_file" "$inbox_url?select=id,read,dismissed&$filter&order=created_at.desc,id.desc&limit=$window"
    tr -d '\r' < "$count_file" | awk -v expected="$expected" 'tolower($1)=="content-range:" {n++; if ($2 ~ ("/" expected "$")) ok++} END {exit !(n==1 && ok==1)}'
    jq -e --argjson n "$expected" --argjson window "$window" 'type=="array" and length==([$n,$window]|min)' "$response_file" >/dev/null
  }
  inbox_patch() {
    local session=$1 filter=$2 payload=$3 expected=$4
    code=$(curl "${H[@]}" -X PATCH -H "Authorization: Bearer $session" -H 'Prefer: return=minimal' -o "$response_file" -w '%{http_code}' "$inbox_url?$filter" --data "$payload")
    test "$code" = "$expected"
  }
  inbox_count "$token" "$scope&dismissed=eq.false" 1200 50
  inbox_count "$token" "$scope&dismissed=eq.false&read=eq.false" 1150 1
  inbox_count "$token" "$target&id=eq.f8000000-0000-4000-8000-000000000090" 0 1
  inbox_count "$pilot_qa_token" "$scope" 0 1
  inbox_patch "$token" "$target&id=eq.f8000000-0000-4000-8000-000000000090" '{"read":true}' 204
  inbox_patch "$pilot_qa_token" "$scope" '{"dismissed":true}' 204
  inbox_patch "$token" "$scope" '{"title":"Forbidden synthetic rewrite"}' 403
  inbox_count "$token" "$scope&dismissed=eq.false&read=eq.false" 1150 1
  inbox_patch "$token" "$scope&dismissed=eq.false&read=eq.false" '{"read":true}' 204
  inbox_count "$token" "$scope&dismissed=eq.false" 1200 50
  inbox_count "$token" "$scope&dismissed=eq.false&read=eq.false" 0 1
  inbox_patch "$token" "$scope&dismissed=eq.false" '{"dismissed":true}' 204
  inbox_count "$token" "$scope&dismissed=eq.false" 0 50
  inbox_count "$token" "$scope&dismissed=eq.true&read=eq.true" 1200 50
  inbox_count "$admin_token" "$target&id=eq.f8000000-0000-4000-8000-000000000090&read=eq.false&dismissed=eq.false" 1 1
  test "$("${db[@]}" psql "${psql_args[@]}" -v a="$actor" -v l="$other_lab" -v admin="$other_id" <<'SQL'
SELECT count(*) FROM public.notifications WHERE user_id=:'a'::uuid AND organization_id=:'l'::uuid AND title='CI isolated inbox #8' AND message LIKE 'Synthetic notice %' AND source_user_id=:'admin'::uuid AND link='/results' AND read AND dismissed;
SQL
)" = 1200
  printf 'Authenticated notification API: exact totals, cross-recipient and cross-lab isolation, protected content and bulk read/dismiss verified.\n'
}
