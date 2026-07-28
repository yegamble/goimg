# goimg meta-repo developer commands. Run `make help` for the list.

.DEFAULT_GOAL := help
SHELL := /bin/bash

ENV_FILE ?= env/local.env

.PHONY: help
help: ## Show this help
	@grep -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

.PHONY: bootstrap
bootstrap: ## Clone/update both component repos
	./bootstrap.sh

.PHONY: dev
dev: bootstrap ## Backend stack up (postgres+redis+jwt-keygen+migrate+api); run the frontend on the host for HMR
	docker compose --profile core up -d --build
	@echo ""
	@echo "Backend up:"
	@echo "  api      http://localhost:$${HTTP_PORT:-8080}"
	@echo "For frontend hot-reload development:"
	@echo "  cd goimg-user && yarn install && NEXT_PUBLIC_GOIMG_API_URL=http://localhost:$${HTTP_PORT:-8080} yarn dev"

.PHONY: up
up: bootstrap ## Full stack incl. the containerised frontend (:3000)
	docker compose --profile core --profile frontend up -d --build

.PHONY: scan
scan: bootstrap ## Core stack + ClamAV malware scanner (:3310)
	docker compose --profile core --profile scan up -d --build
	@echo ""
	@echo "ClamAV up on localhost:3310. NOTE: the api must ALSO be configured to"
	@echo "use it (malware-scan env vars) — see goimg-datalayer/docs/deployment/environment_variables.md."

# Dev hot-reload overlay: air-rebuilt Go api + next dev HMR frontend, both with
# bind-mounted source so code changes reflect WITHOUT down+rebuild. Applied on
# top of the base compose via -f docker-compose.dev.yml (see that file). The
# explicit -f chain disables auto-loading of docker-compose.override.yml, so it is
# passed explicitly (it carries the PROFILE assignment for the included
# postgres/redis services — without it --profile core starts nothing).
DEV_HOT_COMPOSE := docker compose -f docker-compose.yml -f docker-compose.override.yml -f docker-compose.dev.yml

.PHONY: dev-hot
dev-hot: bootstrap ## Full stack with hot reload: air-rebuilt Go api (:8080) + next dev HMR frontend (:3000)
	$(DEV_HOT_COMPOSE) --profile core --profile frontend up -d --build
	@echo ""
	@echo "Hot-reload stack up:"
	@echo "  api      http://localhost:$${HTTP_PORT:-8080}   (edit goimg-datalayer/**/*.go -> air rebuilds)"
	@echo "  frontend http://localhost:$${FRONTEND_PORT:-3000} (edit goimg-user/** -> HMR)"
	@echo "First run is slow: go mod download + cold CGO/vips compile, yarn volume seed. Watch: make dev-hot-logs"

.PHONY: dev-hot-down
dev-hot-down: ## Stop the hot-reload stack (db data + go/yarn cache volumes preserved)
	$(DEV_HOT_COMPOSE) --profile core --profile frontend --profile scan down

.PHONY: dev-hot-logs
dev-hot-logs: ## Tail hot-reload stack logs
	$(DEV_HOT_COMPOSE) --profile core --profile frontend logs -f --tail=100

.PHONY: dev-hot-nuke
dev-hot-nuke: ## Stop hot-reload stack AND delete ALL volumes (db data + go/yarn caches)
	$(DEV_HOT_COMPOSE) --profile core --profile frontend --profile scan down -v

.PHONY: down
down: ## Stop the stack (data volumes preserved)
	docker compose --profile core --profile frontend --profile scan down

.PHONY: nuke
nuke: ## Stop the stack AND delete data volumes (fresh start)
	docker compose --profile core --profile frontend --profile scan down -v

.PHONY: logs
logs: ## Tail all service logs
	docker compose --profile core --profile frontend logs -f --tail=100

.PHONY: test
test: ## Run both repos' canonical CI gates (backend needs the dockerised postgres/redis)
	cd goimg-datalayer && $(MAKE) ci-local
	cd goimg-user && yarn ci

.PHONY: env-check
env-check: ## Show which env template the compose commands would use
	@echo "ENV_FILE=$(ENV_FILE)"; test -f $(ENV_FILE) && echo "exists" || echo "missing — copy env/local.env.example"
