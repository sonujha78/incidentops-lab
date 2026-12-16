SHELL := /bin/bash
.RECIPEPREFIX = >
VERSION ?=

.PHONY: help up down status db-setup deploy rollback test lint restore-test backup-now disk-report disk-cleanup chaos-reset teardown

help: ## list targets
> @grep -E '^[a-zA-Z_-]+:.*## ' Makefile | sed 's/:.*## /  /'

up: ## start the whole stack and create the app database role
> @cp -n deploy/.env.example deploy/.env || true
> @./scripts/render-alertmanager.sh
> @if grep -q app-green deploy/nginx/active/upstream.conf && ! docker ps --format '{{.Names}}' | grep -q app-green; then printf 'set $$app_backend "app-blue:8000";\n' > deploy/nginx/active/upstream.conf; fi
> @cd deploy && BUILDKIT_PROGRESS=plain docker compose up -d --build --wait --wait-timeout 180
> @./scripts/db-setup.sh

down: ## stop everything (data volumes are kept)
> @cd deploy && docker compose --profile green down

status: ## live colour and container states
> @./scripts/chaos.sh status

db-setup: ## create schema and the limited app role
> @./scripts/db-setup.sh

deploy: ## blue/green deploy: make deploy VERSION=0.2.0
> @test -n "$(VERSION)" || (echo "usage: make deploy VERSION=x.y.z"; exit 1)
> @./scripts/deploy.sh $(VERSION)

rollback: ## switch traffic back to the other colour
> @./scripts/rollback.sh

test: ## unit tests
> @cd app && pytest -q

lint: ## Dockerfile, alert rules, Terraform formatting
> @docker run --rm -i hadolint/hadolint:v2.12.0 < app/Dockerfile
> @docker run --rm --entrypoint promtool -v "$$PWD/monitoring/prometheus/rules:/rules:ro" prom/prometheus:v2.55.1 check rules /rules/alerts.yml
> @cd terraform && terraform fmt -check -recursive

restore-test: ## restore the newest backup into a scratch database
> @./scripts/restore-test.sh

backup-now: ## take a backup immediately
> @cd deploy && docker compose restart backup

disk-report: ## what is using disk space
> @./scripts/disk-report.sh

disk-cleanup: ## remove unused incidentops images and old build cache
> @./scripts/disk-cleanup.sh

chaos-reset: ## clear every drill flag
> @./scripts/chaos.sh reset

teardown: ## delete everything this project created (asks first)
> @./scripts/teardown.sh
