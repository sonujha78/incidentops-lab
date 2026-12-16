#!/usr/bin/env bash
# Blue/green deploy.
# Usage: scripts/deploy.sh <version> [--simulate-bad]
# Builds <version> into the idle colour, smoke-tests it, switches traffic,
# verifies through nginx, and keeps the previous colour running for rollback.
set -euo pipefail
export BUILDKIT_PROGRESS=plain COMPOSE_PROGRESS=plain
cd "$(dirname "$0")/../deploy"

VERSION="${1:-}"
MODE="${2:-}"
[[ -n "$VERSION" ]] || { echo "usage: $0 <version> [--simulate-bad]" >&2; exit 1; }

CONF="nginx/active/upstream.conf"

set_env() {  # KEY VALUE -> update or append in .env
  if grep -q "^$1=" .env; then sed -i "s|^$1=.*|$1=$2|" .env; else echo "$1=$2" >> .env; fi
}

ACTIVE="$(grep -o 'app-[a-z]*' "$CONF" | head -1 | sed 's/app-//')"
if [[ "$ACTIVE" == "blue" ]]; then IDLE="green"; else IDLE="blue"; fi
IDLE_UP="$(echo "$IDLE" | tr '[:lower:]' '[:upper:]')"

echo ">> live=$ACTIVE  deploying version $VERSION to idle=$IDLE"
set_env "${IDLE_UP}_VERSION" "$VERSION"
if [[ "$MODE" == "--simulate-bad" ]]; then
  echo ">> simulating a bad release (readiness will fail)"
  set_env "${IDLE_UP}_FORCE_NOT_READY" true
else
  set_env "${IDLE_UP}_FORCE_NOT_READY" false
fi

docker compose --profile green up -d --build --force-recreate --no-deps "app-$IDLE"

# wait for the container healthcheck
CID="$(docker compose --profile green ps -q "app-$IDLE")"
for _ in $(seq 1 30); do
  [[ "$(docker inspect -f '{{.State.Health.Status}}' "$CID")" == "healthy" ]] && break
  sleep 2
done

# smoke test inside the idle container: /health and /ready
if ! docker compose --profile green exec -T "app-$IDLE" python - <<'PY'
import json, sys, urllib.request
base = "http://127.0.0.1:8000"
try:
    h = json.load(urllib.request.urlopen(base + "/health", timeout=3))
    urllib.request.urlopen(base + "/ready", timeout=3)
except Exception as exc:
    print("smoke test FAILED:", exc)
    sys.exit(1)
print("smoke test ok, version", h["version"])
PY
then
  echo "!! smoke test failed. Keeping $ACTIVE live; $IDLE is NOT receiving traffic." >&2
  docker compose --profile green logs --tail 8 "app-$IDLE" >&2 || true
  docker compose --profile green stop "app-$IDLE" >/dev/null
  exit 1
fi

../scripts/switch.sh "$IDLE"

# verify through the public entrypoint; roll back automatically if wrong
sleep 2
LIVE="$(curl -fsS localhost:8080/health 2>/dev/null | python3 -c 'import sys,json; print(json.load(sys.stdin)["version"])' || true)"
if [[ "$LIVE" != "$VERSION" ]]; then
  echo "!! post-switch check failed (saw '$LIVE'). Rolling back to $ACTIVE" >&2
  ../scripts/switch.sh "$ACTIVE"
  exit 1
fi

echo ">> deploy ok: live version $LIVE on $IDLE ($ACTIVE kept running for rollback)"
