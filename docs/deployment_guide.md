# VoiceMart AI — Cloud & Docker Deployment Guide

## 1. Selected Cloud Backend Platform: Render

**Blueprint Architecture (`render.yaml`):**
- **Web Service (`voicemart-ai-backend`):** Docker runtime (`backend/Dockerfile`), `plan: starter` (required for Render Persistent Disks), `healthCheckPath: /api/v1/health/ready`, single Uvicorn worker with proxy header trust (`--proxy-headers --forwarded-allow-ips="*"`).
- **Database (`voicemart-db`):** Render Managed PostgreSQL 17 (`postgresMajorVersion: "17"`, `databaseName: voicemart_ai`, SSL `require`), linked cleanly via `fromDatabase`. Backend `Settings` automatically normalizes `postgres://` and `postgresql://` connection strings to `postgresql+psycopg://` for SQLAlchemy 2.0 + `psycopg` v3 and Alembic.
- **Persistent Disk:** Mounted at `/app/data` (`sizeGB: 1`) with `FAISS_INDEX_DIR=/app/data/faiss_index` so FAISS vectors (`index.faiss` + `metadata.json`) survive restarts and redeployments without rebuilding on every boot.

---

## 2. Docker Local Production Verification

```powershell
cd C:\Users\aksha\Desktop\voicemartapp\VoiceMart-AI

# Local dev stack (PostgreSQL 17 + FastAPI + Persistent FAISS volume)
docker compose up -d --build

# Check health & readiness
curl http://127.0.0.1:8000/api/v1/health/ready
```

For production hosts with an external Managed PostgreSQL instance:
```bash
export DATABASE_URL="postgresql+psycopg://USER:PASS@DB_HOST:5432/voicemart_ai?sslmode=require"
export JWT_SECRET_KEY="<>=32-char-random-secret>"
export CORS_ORIGINS="https://admin.voicemart.example.com"
export GEMINI_API_KEY="<server-gemini-key>"
docker compose -f docker-compose.production.yml up -d --build
```

---

## 3. Render Blueprint Deployment Procedure

1. Push the verified repository (ensuring `.env`, `key.properties`, `*.jks`, and `backend/data/` remain gitignored).
2. In Render Dashboard, select **New -> Blueprint** and connect the repository containing [render.yaml](../render.yaml):
   - Provisions Managed PostgreSQL 17 (`voicemart-db`) and Web Service (`voicemart-ai-backend`).
   - Attaches a 1 GB persistent disk at `/app/data`.
3. In Render Dashboard -> **voicemart-ai-backend -> Environment**, configure manual secrets (`sync: false`):
   - `GEMINI_API_KEY`: Google AI Studio API key (kept strictly server-side).
   - `CORS_ORIGINS`: Explicit HTTPS origin(s) allowed for web/admin clients (comma-separated, no `*` wildcard).
4. Wait for the first deploy: `start.sh` ensures `/app/data/faiss_index` exists, executes `alembic upgrade head` (halting startup if any migration fails), and starts Uvicorn on `$PORT`.
5. Open Render **Shell** once on initial deployment to run the idempotent seeders and build initial FAISS vectors:
   ```bash
   python -m app.database.seed
   python -m app.database.seed_knowledge
   python -c "from app.database.session import SessionLocal; from app.rag import RagIndexManager; db=SessionLocal(); print(RagIndexManager().rebuild_index(db)); db.close()"
   ```
   - `app.database.seed` safely inserts the 5 official categories (`Furniture`, `Electronics`, `Lighting`, `Home Appliances`, `Accessories`) and 45 catalog products without duplicating existing rows.
   - `app.database.seed_knowledge` safely inserts curated accessibility guides and hardware notes.
   - `RagIndexManager().rebuild_index(db)` writes `index.faiss` and `metadata.json` onto persistent `/app/data/faiss_index`. Future catalog changes incrementally update only modified/added chunks.
6. Verify live HTTPS readiness & API responses:
   ```bash
   curl https://<your-render-service>.onrender.com/api/v1/health/ready
   curl https://<your-render-service>.onrender.com/api/v1/products?page_size=5
   ```

---

## 4. Deployment & Release Handoff Checklist

- [ ] `DATABASE_URL` normalized cleanly to `postgresql+psycopg://...` and `DB_SSL_MODE=require` enabled.
- [ ] `DB_POOL_SIZE=5` and `DB_MAX_OVERFLOW=5` configured safely for starter PostgreSQL connection limits.
- [ ] `GEMINI_API_KEY` and `CORS_ORIGINS` set in Render Environment (no secrets committed to Git).
- [ ] `alembic upgrade head` succeeded on Render boot (`GET /api/v1/health/ready` returns `database_connected: true`).
- [ ] Catalog + knowledge seeded once and FAISS index built on `/app/data/faiss_index` (`faiss_available: true`, `vector_count > 0`).
- [ ] After Render URL verification, update `mobile/config/production.json` and rebuild the signed release APK + SHA-256 checksum on [docs/distribution/index.html](distribution/index.html).

---

## 5. Graceful Shutdown & Zero-Downtime Rollouts

- `start.sh` uses `exec uvicorn ...` so `SIGTERM` reaches Uvicorn directly (PID 1).
- FastAPI `lifespan` runs `engine.dispose()` cleanly on shutdown.
- `EXPOSE_DOCS_IN_PRODUCTION=false` disables public `/api/v1/docs` and `/api/v1/openapi.json` in production.
