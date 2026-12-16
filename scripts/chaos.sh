#!/usr/bin/env bash
# Incident drills for IncidentOps Lab.
# Usage: scripts/chaos.sh <on|off|status|crash|crash-fix|leak|slow [seconds]|reset>
set -euo pipefail
export BUILDKIT_PROGRESS=plain COMPOSE_PROGRESS=plain
trap 'echo "!! chaos.sh failed at line $LINENO" >&2' ERR
cd "$(dirname "$0")/../deploy"

CONF="nginx/active/upstream.conf"
active() { grep -o 'app-[a-z]*' "$CONF" | head -1 | sed 's/app-//'; }
other()  { if [[ "$(active)" == "blue" ]]; then echo green; else echo blue; fi; }
up()     { echo "$1" | tr '[:lower:]' '[:upper:]'; }
set_env() { if grep -q "^$1=" .env; then sed -i "s|^$1=.*|$1=$2|" .env; else echo "$1=$2" >> .env; fi; }
recreate() { docker compose --progress quiet --profile green up -d --build --force-recreate --no-deps "$@"; }
reload_nginx() { docker compose exec -T nginx nginx -s reload >/dev/null 2>&1 || true; }

set_chaos() {
  set_env CHAOS_ENABLED "$1"
  recreate "app-$(other)"
  recreate "app-$(active)"
  sleep 15
  reload_nginx
  echo ">> CHAOS_ENABLED=$1 applied to both colours"
}

case "${1:-}" in
  on)  set_chaos true ;;
  off) set_chaos false ;;

  status)
    echo "live colour: $(active)"
    docker compose --profile green ps --format "table {{.Name}}\t{{.Status}}" | grep -E "NAME|app-" || true
    curl -s localhost:8080/health || true; echo
    ;;

  crash)
    A="$(active)"
    set_env "$(up "$A")_FORCE_CRASH" true
    recreate "app-$A"
    echo ">> app-$A (LIVE) is now crash-looping. $(other) is still healthy."
    echo ">> Find out why using Grafana, Loki and the alerts, then roll back."
    ;;

  crash-fix)
    for c in blue green; do set_env "$(up "$c")_FORCE_CRASH" false; done
    recreate "app-$(other)"
    sleep 10
    echo ">> crash flag cleared; $(other) recreated. Live colour untouched: $(active)"
    ;;

  leak)
    A="$(active)"
    CID="$(docker compose --profile green ps -q "app-$A")"
    echo ">> leaking 5 MB every 5s from app-$A (limit 256 MB, OOM expected in ~3 minutes)"
    for i in $(seq 1 55); do
      curl -s --max-time 3 "localhost:8080/chaos/leak?mb=5" || true; echo
      sleep 5
    done
    echo ">> restarts=$(docker inspect -f '{{.RestartCount}}' "$CID" 2>/dev/null || echo '?')"
    docker events --since 10m --until "$(date +%s)" --filter event=oom --format '{{.Time}} OOM {{.Actor.Attributes.name}}' | grep incidentops || echo '>> no OOM event for incidentops containers'
    ;;

  slow)
    DURATION="${2:-300}"
    end=$((SECONDS + DURATION))
    echo ">> sending slow requests for ${DURATION}s (45 parallel, 3s each)"
    while (( SECONDS < end )); do
      seq 1 45 | xargs -P 45 -I{} curl -s -o /dev/null "localhost:8080/chaos/slow?seconds=3"
    done
    echo ">> done"
    ;;

  stale-ip)
    A="$(active)"; C="incidentops-app-$A-1"
    OLD="$(docker inspect -f '{{(index .NetworkSettings.Networks "incidentops_backend").IPAddress}}' "$C")"
    NEW="$(echo "$OLD" | awk -F. '{printf "%s.%s.%s.250", $1,$2,$3}')"
    [[ "$NEW" == "$OLD" ]] && NEW="$(echo "$OLD" | awk -F. '{printf "%s.%s.%s.249", $1,$2,$3}')"
    docker network disconnect incidentops_backend "$C"
    docker network connect --ip "$NEW" --alias "app-$A" incidentops_backend "$C"
    echo ">> app-$A (LIVE) moved from $OLD to $NEW (same as a restart that gets a new IP)."
    echo ">> Does the entrypoint still work? Compare nginx logs with 'docker inspect'."
    ;;

  redis-down) docker compose stop redis; echo ">> redis stopped" ;;
  redis-up)   docker compose start redis; echo ">> redis started" ;;

  db-hog)
    set -a; source <(grep -E '^(POSTGRES_DB|APP_DB_(USER|PASSWORD))=' .env); set +a
    docker rm -f chaos-dbhog >/dev/null 2>&1 || true
    docker run -d --rm --name chaos-dbhog --network incidentops_backend --memory 512m \
      -e PGHOST=db -e PGUSER="$APP_DB_USER" -e PGPASSWORD="$APP_DB_PASSWORD" -e PGDATABASE="$POSTGRES_DB" \
      postgres:16-alpine \
      sh -c 'for i in $(seq 1 45); do psql -qc "SELECT pg_sleep(240)" >/dev/null 2>&1 & done; wait' >/dev/null
    echo ">> a runaway client (role $APP_DB_USER) now holds its 40 allowed connections for 4 minutes"
    ;;

  db-hog-stop) docker rm -f chaos-dbhog >/dev/null 2>&1 || true; echo ">> hog removed" ;;

  reset)
    for c in blue green; do set_env "$(up "$c")_FORCE_CRASH" false; set_env "$(up "$c")_FORCE_NOT_READY" false; done
    set_chaos false
    ;;

  *)
    echo "usage: $0 <on|off|status|crash|crash-fix|leak|slow [seconds]|stale-ip|redis-down|redis-up|db-hog|db-hog-stop|reset>" >&2
    exit 1
    ;;
esac
