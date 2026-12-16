#!/usr/bin/env bash
# Instantly send traffic back to the previous colour.
set -euo pipefail
cd "$(dirname "$0")/../deploy"

CONF="nginx/active/upstream.conf"
ACTIVE="$(grep -o 'app-[a-z]*' "$CONF" | head -1 | sed 's/app-//')"
if [[ "$ACTIVE" == "blue" ]]; then PREV="green"; else PREV="blue"; fi

echo ">> live=$ACTIVE, rolling back to $PREV"
docker compose --profile green up -d --no-deps "app-$PREV" >/dev/null

for _ in $(seq 1 20); do
  if ../scripts/switch.sh "$PREV" 2>/dev/null; then
    echo ">> rollback complete: $(curl -fsS localhost:8080/health)"
    exit 0
  fi
  sleep 2
done
echo "!! rollback failed: $PREV is not ready" >&2
exit 1
