#!/usr/bin/env bash
# Frees space safely: removes only UNUSED incidentops-app images, untagged (dangling)
# images and build cache older than 24h. Never touches volumes or running containers.
set -euo pipefail
echo "before:"; df -h / | tail -1
RUNNING="$(docker ps --format '{{.Image}}')"
for img in $(docker images --format '{{.Repository}}:{{.Tag}}' | grep -E '^incidentops-app:' || true); do
  if ! echo "$RUNNING" | grep -qx "$img"; then
    docker rmi "$img" >/dev/null 2>&1 && echo "removed $img" || true
  fi
done
docker image prune -f >/dev/null
docker buildx prune -f --filter until=24h >/dev/null 2>&1 || true
echo "after:"; df -h / | tail -1
