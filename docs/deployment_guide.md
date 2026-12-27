# VoiceMart AI — Cloud & Docker Deployment Guide

## 1. Recommended Cloud Backend Platform

**Selected Platform: Render (Web Service + Persistent Disk + Managed PostgreSQL)**

Rationale compared against AWS ECS, Google Cloud Run, Azure Container Apps, and Railway:
- **Persistent Storage**: Cloud Run / App Runner containers have ephemeral local filesystems that wipe FAISS indexes on redeploy unless paired with Cloud Storage FUSE/EFS. Render attaches a dedicated persistent disk cleanly (`mountPath: /app/data/faiss_index` in `render.yaml`) alongside native managed PostgreSQL and built-in HTTPS.
- **Note on Cost Tiers**: Render's Free tier lacks persistent disks (FAISS indexes would rebuild from PostgreSQL on cold start). Render Starter with a 1 GB persistent disk preserves `index.faiss` across restarts and deployments.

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

## 3. Cloud Backend Deployment Procedure (Render)

1. Provision Managed PostgreSQL (SSL enabled, private network / IP allowlist, automated daily backups).
2. Connect the repository in Render using root [render.yaml](../render.yaml):
   - Root Directory: `backend`
   - Build Command: `pip install -r requirements.txt`
   - Start Command: `./start.sh` (runs `alembic upgrade head`, then `exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000} --no-access-log --proxy-headers`)
   - Health Check Path: `/api/v1/health/ready`
   - Persistent Disk: `/app/data/faiss_index` (`1 GB`)
3. Populate secret environment variables (`DATABASE_URL`, `GEMINI_API_KEY`, `CORS_ORIGINS`, auto-generated `JWT_SECRET_KEY`).
4. Seed initial catalog if starting from an empty database:
   ```bash
   python -m app.database.seed
   ```
5. Verify HTTPS health and endpoints:
   ```bash
   curl https://api.yourdomain.com/api/v1/health/ready
   ```

## 4. Graceful Shutdown & Zero-Downtime Rollouts

- `start.sh` uses `exec uvicorn ...` so `SIGTERM` reaches Uvicorn directly (PID 1).
- FastAPI `lifespan` runs `engine.dispose()` cleanly on shutdown.
- `EXPOSE_DOCS_IN_PRODUCTION=false` hides `/api/v1/docs` and `/api/v1/openapi.json` publicly in production.
