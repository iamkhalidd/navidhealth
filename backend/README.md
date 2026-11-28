# Navid backend

Go API + PostgreSQL. Plan: [docs/api-plan.md](docs/api-plan.md). Schema: [db/migrations](db/migrations).

## Run locally

Needs Go 1.27+ and PostgreSQL 16+.

```powershell
$env:DATABASE_URL = "postgres://navid:navid@localhost:5432/navid?sslmode=disable"
go run ./cmd/api
```

Or with Docker: `docker compose up --build`.

The API runs migrations on start (turn off with `NAVID_MIGRATE_ON_START=false`). All settings: [.env.example](.env.example).

Check it: `GET http://localhost:8080/healthz` (process up) and `/readyz` (database reachable).

## Test

```powershell
go test ./...
```

Database tests run only when `TEST_DATABASE_URL` points at a throwaway database.

## Layout

| Folder | What |
|---|---|
| `cmd/api` | Server entry point |
| `internal/server` | Routes and middleware wiring |
| `internal/health` | `/healthz`, `/readyz` |
| `internal/platform/config` | Env settings, checked at start |
| `internal/platform/database` | Postgres pool, migrations |
| `internal/platform/httpx` | JSON replies, errors, middleware |
| `db/migrations` | SQL migrations (embedded in the binary) |
