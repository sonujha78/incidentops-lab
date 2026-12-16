#!/usr/bin/env bash
# Instantly send traffic back to the previous colour and verify it.
set -euo pipefail
export BUILDKIT_PROGRESS=plain COMPOSE_PROGRESS=plain
cd "$(dirname "$0")/../deploy"

CONF="nginx/active/upstream.conf"
ACTIVE="$(grep -o 'app-[a-z]*' "$CONF" | head -1 | sed 's/app-//')"
if [[ "$ACTIVE" == "blue" ]]; then PREV="green"; else PREV="blue"; fi

echo ">> live=$ACTIVE, rolling back to $PREV"
docker compose --profile green up -d --no-deps "app-$PREV" >/dev/null

switched=0
for _ in $(seq 1 20); do
  if ../scripts/switch.sh "$PREV" 2>/dev/null; then switched=1; break; fi
  sleep 2
done
[[ "$switched" == 1 ]] || { echo "!! rollback failed: $PREV is not ready" >&2; exit 1; }

# version the target colour is really running
EXPECTED="$(docker compose --profile green exec -T "app-$PREV" python -c \
  "import json,urllib.request; print(json.load(urllib.request.urlopen('http://127.0.0.1:8000/health',timeout=3))['version'])")"

for _ in $(seq 1 10); do
  LIVE="$(curl -fsS localhost:8080/health 2>/dev/null | python3 -c 'import sys,json; print(json.load(sys.stdin)["version"])' || true)"
  if [[ "$LIVE" == "$EXPECTED" ]]; then
    echo ">> rollback complete: live version $LIVE on $PREV"
    exit 0
  fi
  sleep 1
done
echo "!! rollback switched traffic but entrypoint still reports '$LIVE' (expected $EXPECTED)" >&2
exit 1
