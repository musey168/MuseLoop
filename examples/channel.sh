#!/bin/sh
# stdout is the delivery destination. A chat integration replaces this print with its own HTTP send.
set -eu
: "${MUSELOOP_URL:?}" "${MUSELOOP_KEY:?}"
while :; do
  packet=$(curl -fsS --max-time 65 -H "Authorization: Bearer $MUSELOOP_KEY" "$MUSELOOP_URL/v1/cards/next?wait=50")
  card=$(printf '%s' "$packet" | jq -c '.card')
  if [ "$card" != null ]; then
    printf '%s\n' "$card"
    id=$(printf '%s' "$card" | jq -r '.id')
    ack=$(printf '%s' "$card" | jq -c '{version,ref:(.ref // ("curl-"+(.id|tostring)))}')
    curl -fsS -H "Authorization: Bearer $MUSELOOP_KEY" -H 'Content-Type: application/json' -d "$ack" "$MUSELOOP_URL/v1/cards/$id/delivered" >/dev/null
  fi
  [ "${MUSELOOP_ONCE:-0}" != 1 ] || break
done
