#!/usr/bin/env bash
# Removes what THIS project created on this machine. Touches only resources named
# incidentops*; other Docker projects are left alone. Run it last.
set -uo pipefail
cd "$(dirname "$0")/.."
echo "This deletes all incidentops containers, volumes (database data and backups too), networks, images and local secret files."
read -r -p "Type 'yes' to continue: " ans
[[ "$ans" == "yes" ]] || { echo "aborted"; exit 1; }

docker rm -f chaos-dbhog >/dev/null 2>&1
( cd deploy && docker compose --profile green down -v --remove-orphans )
if [[ -f terraform/terraform.tfvars ]]; then ( cd terraform && terraform destroy -auto-approve ); fi
docker images --format '{{.Repository}}:{{.Tag}}' | grep -E '^incidentops-app:' | xargs -r docker rmi
docker volume ls -q | grep -E '^incidentops' | xargs -r docker volume rm
docker network ls --format '{{.Name}}' | grep -E '^incidentops' | xargs -r docker network rm
rm -rf app/.venv terraform/.terraform deploy/.env terraform/terraform.tfvars \
       monitoring/alertmanager/*.secret monitoring/alertmanager/alertmanager.generated.yml

echo
echo "Third-party images (prom/*, grafana/*, postgres, redis, nginx...) were NOT removed because"
echo "your other projects may use them. List them with: docker images"
echo "Manual steps: revoke any GitHub tokens you created, delete this folder, clear shell history if needed."
