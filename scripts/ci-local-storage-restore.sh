#!/usr/bin/env bash
# Local synthetic object-storage backup/replay, never a hosted recovery drill.
set -euo pipefail
set +x
umask 077
test "${CI:-}" = true
test "${GITHUB_ACTIONS:-}" = true
test "${TEST_EMAIL:-}" = ci-admin@lablogic.test
status=$(supabase status -o json)
api=$(jq -er '.API_URL' <<<"$status")
key=$(jq -er '.ANON_KEY // .PUBLISHABLE_KEY' <<<"$status")
[[ "$api" =~ ^http://(127\.0\.0\.1|localhost):([0-9]+)$ ]]
port=${BASH_REMATCH[2]}
project_id=$(sed -n 's/^project_id = "\([a-zA-Z0-9_-]*\)"$/\1/p' supabase/config.toml)
test -n "$project_id"
container="supabase_db_$project_id"
gateway="supabase_kong_$project_id"
test "$(docker inspect --format '{{.State.Running}}' "$container")" = true
test "$(docker inspect --format '{{.State.Running}}' "$gateway")" = true
docker port "$gateway" 8000/tcp | grep -Eq ":${port}$"
db=(docker exec -i "$container" sh -c 'set -eu; export PGPASSWORD="${POSTGRES_PASSWORD:?Local database password unavailable}"; exec "$@"' sh)
psql_args=(-X -w -h /var/run/postgresql -U supabase_admin -v ON_ERROR_STOP=1 -At -d postgres)
query() { "${db[@]}" psql "${psql_args[@]}" -c "$1"; }
# Verify the actual local DB has the previously registered synthetic admin.
identity=$(query "SELECT o.id::text || ' ' || p.id::text FROM public.organizations o JOIN public.profiles p ON p.organization_id=o.id JOIN auth.users a ON a.id=p.id JOIN public.user_roles u ON u.user_id=p.id AND u.organization_id=o.id AND u.role='admin' WHERE o.slug='ci-laboratory' AND o.name='CI Laboratory' AND a.email='ci-admin@lablogic.test'")
read -r org actor <<<"$identity"
for id in "$org" "$actor"; do [[ "$id" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]; done
test "$identity" = "$org $actor"
H=(-sS --noproxy '*' --max-time 60 -H "apikey: $key")
login=$(curl "${H[@]}" --fail -H 'Content-Type: application/json' "$api/auth/v1/token?grant_type=password" --data "$(jq -nc --arg e "$TEST_EMAIL" --arg p "$TEST_PASSWORD" '{email:$e,password:$p}')")
test "$(jq -er '.user.id' <<<"$login")" = "$actor"
token=$(jq -er '.access_token' <<<"$login")
A=(-H "Authorization: Bearer $token")
buckets=(compliance-documents org-logos avatars)
names=("$org/ci-restore-evidence.pdf" "$org/ci-restore-logo.png" "$actor/ci-restore-avatar.png")
files=(compliance.pdf logo.png avatar.png)
mimes=(application/pdf image/png image/png)
where="(bucket_id='${buckets[0]}' AND name='${names[0]}') OR (bucket_id='${buckets[1]}' AND name='${names[1]}') OR (bucket_id='${buckets[2]}' AND name='${names[2]}')"
count_objects() { query "SELECT count(*) FROM storage.objects WHERE $where"; }
test "$(count_objects)" = 0
work=$(mktemp -d)
remove_object() {
  local i=$1
  curl "${H[@]}" "${A[@]}" --fail -H 'Content-Type: application/json' -X DELETE \
    "$api/storage/v1/object/${buckets[i]}" --data "$(jq -nc --arg n "${names[i]}" '{prefixes:[$n]}')" >/dev/null
}
cleanup() {
  local rc=$? i
  trap - EXIT
  for i in 0 1 2; do remove_object "$i" || rc=1; done
  rm -rf "$work"
  exit "$rc"
}
trap cleanup EXIT
mkdir "$work/original" "$work/backup" "$work/restored" "$work/download"
# Real but synthetic files, not a client report or a logo from production.
python3 - "$work/original/compliance.pdf" <<'PY'
import sys
from pathlib import Path
stream = b'BT /F1 12 Tf 24 48 Td (Synthetic storage restore evidence) Tj ET\n'
objects = [b'<< /Type /Catalog /Pages 2 0 R >>', b'<< /Type /Pages /Kids [3 0 R] /Count 1 >>', b'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 100] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>', b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>', b'<< /Length %d >>\nstream\n'%len(stream)+stream+b'endstream']
pdf = bytearray(b'%PDF-1.4\n'); offsets = [0]
for i, obj in enumerate(objects, 1):
    offsets.append(len(pdf)); pdf += f'{i} 0 obj\n'.encode()+obj+b'\nendobj\n'
xref = len(pdf); pdf += b'xref\n0 6\n0000000000 65535 f \n'
for offset in offsets[1:]: pdf += f'{offset:010} 00000 n \n'.encode()
pdf += f'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n'.encode()
Path(sys.argv[1]).write_bytes(pdf)
PY
printf '%s' 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZkAAAAASUVORK5CYII=' | base64 --decode > "$work/original/logo.png"
cp "$work/original/logo.png" "$work/original/avatar.png"
pdftotext "$work/original/compliance.pdf" "$work/pdf.txt"
grep -Fq 'Synthetic storage restore evidence' "$work/pdf.txt"
upload() {
  local i=$1 dir=$2
  curl "${H[@]}" "${A[@]}" --fail -H "Content-Type: ${mimes[i]}" -H 'x-upsert: false' \
    -X POST "$api/storage/v1/object/${buckets[i]}/${names[i]}" --data-binary "@$dir/${files[i]}" >/dev/null
}
download() {
  local i=$1 dir=$2
  curl "${H[@]}" "${A[@]}" --fail "$api/storage/v1/object/authenticated/${buckets[i]}/${names[i]}" --output "$dir/${files[i]}"
}
for i in 0 1 2; do
  upload "$i" "$work/original"
  download "$i" "$work/backup"
  cmp "$work/original/${files[i]}" "$work/backup/${files[i]}"
done
test "$(count_objects)" = 3
metadata() { query "SELECT bucket_id||'|'||name||'|'||coalesce(metadata->>'mimetype','')||'|'||coalesce(metadata->>'size','') FROM storage.objects WHERE $where ORDER BY bucket_id,name"; }
before=$(metadata)
for i in 0 1 2; do
  grep -Fxq "${buckets[i]}|${names[i]}|${mimes[i]}|$(wc -c < "$work/backup/${files[i]}" | tr -d ' ')" <<<"$before"
done
# Archive manifest binds bucket, path, MIME, size and file digest; do not
# restore from the original source directory.
for i in 0 1 2; do
  jq -nc --arg bucket "${buckets[i]}" --arg path "${names[i]}" --arg mime "${mimes[i]}" --arg file "${files[i]}" --arg hash "$(sha256sum "$work/backup/${files[i]}" | cut -d ' ' -f1)" --argjson bytes "$(wc -c < "$work/backup/${files[i]}" | tr -d ' ')" '{bucket:$bucket,path:$path,mime:$mime,file:$file,sha256:$hash,bytes:$bytes}'
done | jq -s '{schema_version:1,objects:.}' > "$work/backup/manifest.json"
tar -C "$work/backup" -czf "$work/archive.tgz" manifest.json compliance.pdf logo.png avatar.png
test -s "$work/archive.tgz"
for i in 0 1 2; do remove_object "$i"; done
test "$(count_objects)" = 0
rm -rf "$work/backup" "$work/original"
tar -C "$work/restored" -xzf "$work/archive.tgz"
for i in 0 1 2; do
  hash=$(sha256sum "$work/restored/${files[i]}" | cut -d ' ' -f1)
  bytes=$(wc -c < "$work/restored/${files[i]}" | tr -d ' ')
  jq -e --arg b "${buckets[i]}" --arg p "${names[i]}" --arg m "${mimes[i]}" --arg f "${files[i]}" --arg h "$hash" --argjson n "$bytes" 'any(.objects[]; .bucket==$b and .path==$p and .mime==$m and .file==$f and .sha256==$h and .bytes==$n)' "$work/restored/manifest.json" >/dev/null
  upload "$i" "$work/restored"
  download "$i" "$work/download"
  cmp "$work/restored/${files[i]}" "$work/download/${files[i]}"
done
test "$(count_objects)" = 3
test "$(metadata)" = "$before"
# Private document remains inaccessible without the authenticated user.
code=$(curl "${H[@]}" --output /dev/null --write-out '%{http_code}' "$api/storage/v1/object/authenticated/${buckets[0]}/${names[0]}")
case "$code" in 400|401|403|404) ;; *) exit 1 ;; esac
for i in 0 1 2; do remove_object "$i"; done
test "$(count_objects)" = 0
rm -rf "$work"
trap - EXIT
echo 'Local object backup/replay: synthetic compliance PDF, organization logo and avatar restored byte-identically with original paths, MIME and sizes; private access and cleanup verified. Hosted storage backup and recovery remain unverified.'
