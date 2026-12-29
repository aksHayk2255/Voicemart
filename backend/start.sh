#!/bin/sh
set -eu

# Ensure ephemeral or mounted FAISS directory exists cleanly on startup
mkdir -p "${FAISS_INDEX_DIR:-/tmp/voicemart_faiss}"

# Run Alembic schema migrations cleanly before serving traffic
if [ "${RUN_MIGRATIONS_ON_START:-true}" = "true" ]; then
    alembic upgrade head
fi

# Start single-worker Uvicorn (fits Render Free 512 MB RAM and shares FAISS + rate limiters)
exec uvicorn app.main:app \
    --host 0.0.0.0 \
    --port "${PORT:-8000}" \
    --no-access-log \
    --proxy-headers \
    --forwarded-allow-ips="${FORWARDED_ALLOW_IPS:-*}"
