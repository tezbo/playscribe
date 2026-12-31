#!/usr/bin/env bash
# bug-279, one time: counts (MODE=count) or deletes (MODE=delete) the old records without alerts, through the relay's POST /admin/devices/old.
# The job log is public, so the answer is printed only encrypted to COUNT_KEY (the requester's RSA public key, PEM): never a number in the clear.
set -euo pipefail
: "${CLOUDFLARE_API_TOKEN:?CLOUDFLARE_API_TOKEN is required}" "${COUNT_KEY:?COUNT_KEY is required}"
case "${MODE:-count}" in (count) body='{}' ;; (delete) body='{"delete":true}' ;; (*) echo "MODE is count or delete" >&2; exit 1 ;; esac
here="$(cd "$(dirname "$0")" && pwd)"
ADMIN="$(printf 'relay-admin:%s' "$CLOUDFLARE_API_TOKEN" | sha256sum | cut -d' ' -f1)"
echo "::add-mask::$ADMIN"
tmp="$(mktemp -d)"
printf '%s\n' "$COUNT_KEY" > "$tmp/key.pem"
# Before anything is deleted: a key that can't seal the answer would lose the count.
printf ok | openssl pkeyutl -encrypt -pubin -inkey "$tmp/key.pem" -pkeyopt rsa_padding_mode:oaep -out /dev/null
code="$(curl -sS -o "$tmp/answer" -w '%{http_code}' -X POST -H "Authorization: Bearer $ADMIN" -H 'Content-Type: application/json' -d "$body" "$(cat "$here/url.txt")/admin/devices/old")"
echo "relay answered $code"
echo "sealed: $(head -c 180 "$tmp/answer" | openssl pkeyutl -encrypt -pubin -inkey "$tmp/key.pem" -pkeyopt rsa_padding_mode:oaep | base64 -w0)"
[ "$code" = 200 ]
