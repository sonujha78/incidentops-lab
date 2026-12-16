#!/usr/bin/env bash
# Read-only report of what uses disk space.
set -euo pipefail
echo "== host root filesystem"; df -h / | tail -2
echo; echo "== docker disk usage"; docker system df
echo; echo "== incidentops images"
docker images --format '{{.Repository}}:{{.Tag}}  {{.Size}}' | grep -E '^incidentops-app' || echo "(none)"
echo; echo "== incidentops volumes"
docker system df -v 2>/dev/null | awk '/^VOLUME NAME/{f=1;next} /^$/{f=0} f && $1 ~ /^incidentops/ {print $1, $NF}' || true
echo; echo "== build cache"; docker buildx du 2>/dev/null | tail -2 || true
