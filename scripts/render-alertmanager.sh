#!/usr/bin/env bash
# Builds monitoring/alertmanager/alertmanager.generated.yml from the template
# and the (gitignored) secret file. Run before `docker compose up`.
set -euo pipefail
cd "$(dirname "$0")/../monitoring/alertmanager"

SECRET_FILE="discord_webhook.secret"
URL="$(tr -d '[:space:]' < "$SECRET_FILE" 2>/dev/null || true)"

if [[ "$URL" != https://* ]]; then
  echo "warning: no valid Discord webhook in $SECRET_FILE; using a placeholder (alerts will not be delivered)" >&2
  URL="https://discord.com/api/webhooks/000000000000000000/placeholder"
fi

sed "s|__WEBHOOK_URL__|${URL}|" alertmanager.yml.tmpl > alertmanager.generated.yml
chmod 644 alertmanager.generated.yml
echo "rendered alertmanager.generated.yml"
