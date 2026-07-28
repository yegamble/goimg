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
