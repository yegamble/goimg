# goimg architecture

goimg is two services joined by one HTTP contract. The browser talks to the
Next.js frontend for pages and to the Go api for data; the frontend has no
database of its own.

```
            ┌───────────────┐
            │    Browser    │
            └───┬───────┬───┘
       pages/UI │       │ /api/v1 (JSON, JWT bearer)
                ▼       ▼
   ┌────────────────┐  ┌─────────────────────┐
   │  goimg-user    │  │  goimg-datalayer    │
   │  Next.js :3000 │  │  api (chi) :8080    │
   └────────────────┘  └──┬────────┬─────────┘
                          │        │
                          ▼        ▼
                   ┌──────────┐ ┌────────┐   optional, profile-gated:
                   │ Postgres │ │ Redis  │   clamav :3310 (scan)
                   │ 16 :5432 │ │ 7 :6379│   ipfs :5001/:8081 (ipfs)
                   └──────────┘ └────────┘   minio :9000 (s3)
```

## Services

- **goimg-user** (Next.js 15 App Router, React 19, Tailwind v4). Serves the UI
  on :3000. Calls the api from the browser via `NEXT_PUBLIC_GOIMG_API_URL` —
  a **build-time** value in the containerised image, a runtime env in
  `yarn dev`. Currently mock-data-first; the API client seam is the
  hand-written types in `src/types/api.ts`.
- **goimg-datalayer api** (Go 1.25, chi, sqlx). All state and business logic:
  accounts, JWT RS256 auth, image upload + bimg/libvips processing, galleries,
  tags, social features. OpenAPI 3.0.3 spec at `api/openapi/openapi.yaml` is
  the contract source of truth (oapi-codegen generates the server). An asynq
  worker entrypoint exists but is currently a stub.

## Where state lives

| Store | What | Compose home |
|-------|------|--------------|
| PostgreSQL 16 | All relational data; schema owned by goose migrations in `goimg-datalayer/migrations/` | `postgres_data` volume |
| Redis 7 | Cache / sessions / (future) asynq queues | `redis_data` volume |
| Local disk | Original + derived image files (`STORAGE_BASE_PATH`) | `api_uploads` volume |
| JWT certs | RS256 keypair generated once by the `jwt-keygen` one-shot | `jwt_certs` volume |

ClamAV, IPFS and MinIO are optional profile-gated dependencies; the api
currently wires no-op stubs for IPFS/NSFW, so they serve forward compatibility
and standalone use.

## The contract seam

The api and frontend share nothing but HTTP. Backend truth is
`goimg-datalayer/api/openapi/openapi.yaml`; the frontend mirrors it by hand in
`src/types/api.ts` (no codegen yet). Breaking changes are staged back-compat:
additive backend change → frontend update → backend removal.

## Run modes

- **`make dev`** — dependencies + migrate + jwt-keygen + api in Docker
  (`--profile core`); frontend on the host via `yarn dev` for HMR. The default
  developer loop.
- **`make up`** — adds the containerised frontend (`--profile frontend`,
  :3000), with `NEXT_PUBLIC_GOIMG_API_URL` baked into the image at build time.
- **Backend-only** — goimg-datalayer's own `docker/docker-compose.yml` starts
  just the dependency services; run the api with `go run ./cmd/api` on the
  host. That file is `include:`d by the meta-repo compose, so the definitions
  exist in exactly one place.
