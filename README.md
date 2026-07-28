# goimg

A clean-room, Flickr-inspired image gallery platform. goimg is split across
**two independent repositories**, tied together by this lightweight **meta-repo**:

| Repo | What | Stack |
|------|------|-------|
| [`goimg-datalayer`](https://github.com/yegamble/goimg-datalayer) | Backend / HTTP API | Go 1.25, chi, PostgreSQL 16 (sqlx), Redis, bimg/libvips, goose, Docker |
| [`goimg-user`](https://github.com/yegamble/goimg-user) | Frontend | Next.js 15, React 19, TypeScript, Tailwind CSS v4, Catalyst UI |

Each repo is self-contained — its own `go.mod` / `package.json`, Docker setup, and
GitHub Actions CI. The repos share no code: the only seam between them is the
backend's HTTP API. `NEXT_PUBLIC_GOIMG_API_URL` is the reserved convention for
the frontend's API base URL — today the frontend still renders mock data (no API
client is wired yet), and being a `NEXT_PUBLIC_*` variable it gets **inlined at
build time** into the frontend bundle/image (see
[`docs/architecture.md`](docs/architecture.md)).

## Prerequisites

- **Docker** with Compose **v2.20+** (the root compose uses `include:` and profiles).
- **GNU make** and **git**.
- **Node.js 20+** with **corepack/yarn**, for host-side frontend dev
  (goimg-user is yarn 4 via corepack — `npm install` is unsupported).

`bootstrap.sh` clones the two sibling checkouts (`goimg-datalayer`, `goimg-user`)
automatically; they are git-ignored by this repo.

> **Note:** `goimg-user` is currently a **private** repository — cloning it
> requires git credentials with access. Without them,
> `GOIMG_BOOTSTRAP_COMPONENTS="goimg-datalayer" ./bootstrap.sh` bootstraps the
> backend alone, and `meta-ci` degrades gracefully (it validates the frontend
> checkout only when a `COMPONENTS_READ_TOKEN` repo secret is configured or the
> repo is made public).

## Quick start

```bash
git clone https://github.com/yegamble/goimg.git
cd goimg
make dev                  # bootstrap + backend stack (postgres, redis, jwt-keygen, migrate, api :8080)

# Frontend (in another shell) — Next.js dev with HMR against the live backend:
cd goimg-user && yarn install && NEXT_PUBLIC_GOIMG_API_URL=http://localhost:8080 yarn dev
```

Run the whole stack in containers (frontend on :3000) with `make up`. The
`jwt-keygen` one-shot generates the RS256 keypair the api requires for auth on
first run (persisted in a named volume); `migrate` applies goose migrations —
neither needs manual attention.

## Everyday commands

| Command | What it does |
|---------|--------------|
| `make dev` | Backend stack (postgres, redis, jwt-keygen, migrate, api :8080); run the frontend on the host for HMR. |
| `make up` | Full stack in containers, including the frontend on :3000. |
| `make dev-hot` | Full stack in Docker with live reload (see below); tail with `make dev-hot-logs`. |
| `make dev-hot-down` | Stop the hot-reload stack; data volumes preserved. |
| `make dev-hot-nuke` | **Destructive.** Stop hot-reload stack and delete all volumes (db data + caches). |
| `make scan` | Core stack + ClamAV (:3310); the api must also be configured to use it. |
| `make test` | Run **both** repos' canonical CI gates: `goimg-datalayer` `make ci-local`, `goimg-user` `yarn ci`. |
| `make logs` | Tail all service logs. |
| `make down` | Stop the stack; data volumes preserved. |
| `make nuke` | **Destructive.** Stop the stack and delete data volumes (fresh start). |
| `make env-check` | Show which env template the compose commands would use. |
| `make help` | List all targets. |

## Hot reload (`make dev-hot`)

`make dev-hot` runs the **whole stack in Docker with live reload** — no image
rebuilds while developing:

- **api**: [`air`](https://github.com/air-verse/air) on the bind-mounted
  `goimg-datalayer/` tree recompiles and restarts in ~1–3s on the same port
  `:8080`. The dev image carries the CGO toolchain + libvips headers bimg needs;
  air, the Go module cache, and the build cache all live in named volumes.
- **frontend**: `next dev` (webpack + polling) on the bind-mounted `goimg-user/`
  tree HMRs instantly; `node_modules` and `.next` live in named volumes so the
  host's macOS-arch `node_modules` never clobbers the container's.

**First run is slow** (once): volume seed, `go mod download`, a cold CGO/libvips
compile, and `yarn install` — a few minutes; later starts are fast.
`NEXT_PUBLIC_GOIMG_API_URL` is a **runtime** env here and must be a
browser-reachable host URL, **not** `http://api:8080`; if you override
`HTTP_PORT`, match it:

```bash
HTTP_PORT=8088 NEXT_PUBLIC_GOIMG_API_URL=http://localhost:8088 make dev-hot
```

The dev overlay only applies when `-f docker-compose.dev.yml` is passed; `make
up`, `make dev`, and both component repos' Dockerfiles are untouched. The dev-only
images live in this meta-repo under [`docker/`](docker/), so the
`goimg-datalayer` / `goimg-user` checkouts stay pristine.

## Optional services

goimg-datalayer's compose ships three optional dependencies, profile-gated so the
core stack stays lean:

- **`--profile scan`** — ClamAV malware scanning of uploads (`make scan`).
- **`--profile ipfs`** — a Kubo IPFS node for content-addressed storage.
- **`--profile s3`** — MinIO, an S3-compatible object store for local S3 development.

The api currently wires **no-op stubs** for IPFS and NSFW detection, so these
profiles are for forward compatibility and standalone experimentation — starting
them does not change api behaviour until the corresponding integrations land and
are configured (see
[`goimg-datalayer/docs/deployment/environment_variables.md`](https://github.com/yegamble/goimg-datalayer/blob/main/docs/deployment/environment_variables.md)).

## The API contract

`goimg-datalayer/api/openapi/openapi.yaml` (OpenAPI 3.0.3, ~92 paths under
`/api/v1`, RFC 7807 errors) is the source of truth for the HTTP API.
oapi-codegen generates the Go server from it; `make validate-openapi` guards the
spec in backend CI. The frontend currently keeps **hand-written types** in
`goimg-user/src/types/api.ts` as its seam — there is no frontend codegen yet, so
keeping that file honest against the spec is a manual step when the API changes.

A breaking API change spans two repos with no atomic commit — stage it back-compat:

1. Land the additive, back-compat change in `goimg-datalayer` (spec + server together).
2. Update `goimg-user` (including `src/types/api.ts`) to the new shape.
3. Remove the old endpoint in a later `goimg-datalayer` change.

## CI

Each repo runs its own GitHub Actions:
- **goimg-datalayer** — `CI` (the `make ci-local` gate: fmt → vet → lint → unit →
  domain coverage → validate-openapi → build), `Security Scanning`, `Auto-merge`.
- **goimg-user** — `CI` (lint / typecheck / test / build / Cypress e2e), `Commitlint`.

This meta-repo runs `meta-ci` (validates `bootstrap.sh` and the full-stack
compose config).

## Repo layout & docs

`bootstrap.sh` is idempotent: it clones each component if missing, otherwise
`git pull --ff-only`. The `./goimg-datalayer` and `./goimg-user` directories are
independent git checkouts, git-ignored by this repo.

| Doc | What |
|-----|------|
| [`docs/architecture.md`](docs/architecture.md) | The two-service topology, where state lives, and dev vs containerised run modes. |
| [`goimg-datalayer/claude/mvp_features.md`](https://github.com/yegamble/goimg-datalayer/blob/main/claude/mvp_features.md) | The product requirements spec (MVP feature set). |
| [`goimg-datalayer/docs/deployment/environment_variables.md`](https://github.com/yegamble/goimg-datalayer/blob/main/docs/deployment/environment_variables.md) | Every backend env var, defaults and semantics. |
| [`goimg-datalayer/docs/`](https://github.com/yegamble/goimg-datalayer/tree/main/docs) | Backend docs: API, deployment, operations, security, testing. |
| [`goimg-user/docs/`](https://github.com/yegamble/goimg-user/tree/main/docs) | Frontend docs: app router, components, code style, testing. |

## Why a meta-repo, not submodules?

The components talk only over HTTP at runtime, and each repo commits and pushes
independently. A submodule pins a commit SHA and forces a
commit-child → bump-pointer → push-parent transaction on every sync. The meta-repo
gives the same "one place to clone and run" without any of that.

## License
goimg is licensed under the [MIT License](LICENSE). Both component repos
(goimg-datalayer, goimg-user) carry the same license.
