#!/usr/bin/env bash
# Switch live traffic between blue and green. Usage: scripts/switch.sh blue|green
set -euo pipefail

COLOR="${1:-}"
case "$COLOR" in
  blue|green) ;;
  *) echo "usage: $0 blue|green" >&2; exit 1 ;;
esac

cd "$(dirname "$0")/../deploy"
CONF="nginx/active/upstream.conf"

# target must be running and ready before we send traffic to it
if ! docker compose --profile green exec -T "app-$COLOR" python -c \
  "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/ready', timeout=3).status == 200 else 1)" \
  >/dev/null 2>&1; then
  echo "app-$COLOR is not running or not ready; refusing to switch" >&2
  exit 1
fi

cp "$CONF" "$CONF.bak"
printf 'set $app_backend "app-%s:8000";\n' "$COLOR" > "$CONF"

if docker compose exec -T nginx nginx -t >/dev/null 2>&1; then
  docker compose exec -T nginx nginx -s reload
  echo "traffic now routed to $COLOR"
else
  cp "$CONF.bak" "$CONF"
  echo "nginx config test failed; reverted" >&2
  docker compose exec -T nginx nginx -t >&2 || true
  exit 1
fi
