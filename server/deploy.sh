#!/bin/zsh
# Deploys the meds server to the homebase server and locks it with a token.
# The token lives in secrets/token (generated once); the iPhone app gets it at install time.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p secrets && chmod 700 secrets
[[ -s secrets/token ]] || { openssl rand -hex 24 > secrets/token; chmod 600 secrets/token; }

GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o bin/meds-linux-amd64 .
homebase deploy --volume /data --health /healthz --memory 64m

URL=$(homebase status --prod --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["url"])')
TOKEN=$(<secrets/token)
if [[ $(curl -s -o /dev/null -w '%{http_code}' -H "authorization: Bearer $TOKEN" "$URL/api/sync?since=999999999") != 200 ]]; then
  homebase env set MEDS_TOKEN="$TOKEN" MEDS_TZ="${MEDS_TZ:-$(readlink /etc/localtime | sed 's|.*/zoneinfo/||')}" --prod
  for i in {1..30}; do
    [[ $(curl -s -o /dev/null -w '%{http_code}' -H "authorization: Bearer $TOKEN" "$URL/api/sync?since=999999999") == 200 ]] && break
    sleep 2
  done
fi
echo "\n  ● $URL is live (token: server/secrets/token)"
