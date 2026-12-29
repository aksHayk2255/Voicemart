# VoiceMart AI — Zero-Cost Cloud Deployment Guide (Render Free + Neon Free + GitHub)

## 1. Zero-Cost Production Architecture ($0 / month)

- **FastAPI Backend (`render.yaml`):** **Render Free Web Service** (`plan: free`, Docker runtime via [backend/Dockerfile](../backend/Dockerfile), `healthCheckPath: /api/v1/health/ready`).
- **PostgreSQL 17:** **Neon Free PostgreSQL** (`sslmode=require`), connected via `DATABASE_URL` (`postgres://` and `postgresql://` are normalized automatically to `postgresql+psycopg://` for SQLAlchemy 2.0 + `psycopg` v3 and Alembic).
- **Ephemeral FAISS Vector Index:** Rebuilt automatically from PostgreSQL into `/tmp/voicemart_faiss` (`FAISS_INDEX_DIR=/tmp/voicemart_faiss`, `REBUILD_FAISS_ON_START=true`) whenever the Render Free container restarts or wakes from sleep.
- **Product Images:** All 45 catalog `.jpg` files under `backend/static/products/` are baked into the Docker image (`COPY static ./static`), avoiding reliance on local disk persistence. Future admin catalog imports store records in Neon PostgreSQL and accept external HTTPS `image_url` links.
- **Public APK Hosting & Website:** **GitHub Releases** (signed `.apk` + `.sha256`) and **GitHub Pages** ([docs/distribution/index.html](distribution/index.html)).

---

## 2. Render Free Compatibility & Memory Profile

- Render Free provides **512 MB RAM**, ephemeral storage, and automatic spin-down after 15 minutes of inactivity.
- [requirements.txt](../backend/requirements.txt) intentionally excludes PyTorch/SentenceTransformers and uses lightweight `local-semantic-v1` + `faiss-cpu` (`IndexFlatIP`), keeping memory usage well below 512 MB in a single Uvicorn worker (`--workers 1` in [start.sh](../backend/start.sh)).
- `DB_POOL_SIZE=3` and `DB_MAX_OVERFLOW=2` prevent connection exhaustion on Neon Free serverless limits.
- Every Render boot runs `alembic upgrade head`, seeds empty catalog tables once if needed (`AUTO_SEED_EMPTY_DB=true` — safely skipped whenever products already exist), and rebuilds ephemeral FAISS vectors (`~62` chunks in `< 1s`).

---

## 3. Exact Manual Zero-Cost Deployment Steps

### Step A — Create Neon Free PostgreSQL 17 Database
1. Sign in to [Neon](https://neon.tech) and create a free project (`PostgreSQL 17`).
2. Create or use the default database (e.g., `voicemart_ai`).
3. Copy the **Direct** PostgreSQL connection string (`postgresql://USER:PASSWORD@ep-....aws.neon.tech/voicemart_ai?sslmode=require`).

### Step B — Deploy FastAPI Backend on Render Free
1. Sign in to [Render](https://render.com) -> **New -> Blueprint** (or **Web Service**) pointing to your GitHub repository (`aksHayk2255/Voicemart`, branch `main`), using [render.yaml](../render.yaml).
2. In Render Dashboard -> `voicemart-ai-backend` -> **Environment**, configure the three secret/manual variables (`sync: false`):
   - `DATABASE_URL`: Paste your Neon Free PostgreSQL connection string.
   - `GEMINI_API_KEY`: Paste your Google AI Studio API key (kept strictly server-side).
   - `CORS_ORIGINS`: Set your GitHub Pages origin (e.g., `https://aksHayk2255.github.io`, no trailing slash, no `*`).
3. Trigger/wait for deploy completion. On first boot, Render automatically:
   - Executes `alembic upgrade head` against Neon.
   - Executes `seed_empty_database_if_needed(db)` (inserts 5 categories, 45 products, and curated knowledge docs once; skips safely on subsequent restarts).
   - Reconstructs the FAISS vector index at `/tmp/voicemart_faiss` (`REBUILD_FAISS_ON_START=true`).
4. Verify live backend & database connectivity:
   ```bash
   curl https://<your-render-service>.onrender.com/api/v1/health/ready
   curl https://<your-render-service>.onrender.com/api/v1/products?page_size=5
   ```
   Confirm `database_connected: true`, `gemini_configured: true`, and `faiss_index.vector_count >= 50`.

*(Optional manual seeding from your PC if `AUTO_SEED_EMPTY_DB=false`)*:
```powershell
cd VoiceMart-AI\backend
$env:DATABASE_URL="postgresql+psycopg://USER:PASSWORD@NEON_HOST/voicemart_ai?sslmode=require"
.\.venv\Scripts\alembic.exe upgrade head
.\.venv\Scripts\python.exe -m app.database.seed
.\.venv\Scripts\python.exe -m app.database.seed_knowledge
```

### Step C — Publish Distribution Page & APK on GitHub (After Render URL Verification)
1. Only **after** Render HTTPS endpoints pass verification, update `API_BASE_URL` in [mobile/config/production.json](../mobile/config/production.json) and rebuild the signed release APK locally (never commit `key.properties` or `upload-keystore.jks`).
2. Compute the new APK SHA-256 checksum (`Get-FileHash app-release.apk -Algorithm SHA256`), update [docs/distribution/index.html](distribution/index.html) and `.sha256`, and push to GitHub.
3. In GitHub -> **Releases -> Draft a new release** (e.g., tag `v1.0.0`):
   - Upload `app-release.apk` renamed to `voicemart-ai-v1.0.0-release.apk`.
   - Upload `voicemart-ai-v1.0.0-release.apk.sha256`.
4. In GitHub -> **Settings -> Pages**:
   - Serve `/docs` from branch `main` (or publish `docs/distribution/`), then open `https://akshayk2255.github.io/Voicemart/distribution/`.
