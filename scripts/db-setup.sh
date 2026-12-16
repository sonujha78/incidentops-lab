#!/usr/bin/env bash
# Idempotent: creates the schema and the limited application role.
# The app connects as APP_DB_USER (no superuser, CONNECTION LIMIT 40) so that
# admin, exporter and backup connections are never starved.
set -euo pipefail
cd "$(dirname "$0")/../deploy"
set -a; source <(grep -E '^(POSTGRES_(USER|DB)|APP_DB_(USER|PASSWORD))=' .env); set +a

docker compose exec -T db psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 \
  -v u="$APP_DB_USER" -v pw="$APP_DB_PASSWORD" -v db="$POSTGRES_DB" <<'SQL'
SELECT format('CREATE ROLE %I LOGIN', :'u') WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'u') \gexec
SELECT format('ALTER ROLE %I LOGIN PASSWORD %L CONNECTION LIMIT 40', :'u', :'pw') \gexec
CREATE TABLE IF NOT EXISTS items (id SERIAL PRIMARY KEY, name TEXT);
GRANT CONNECT ON DATABASE :"db" TO :"u";
GRANT USAGE ON SCHEMA public TO :"u";
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO :"u";
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO :"u";
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO :"u";
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO :"u";
SQL
echo ">> role $APP_DB_USER ready"
