#!/bin/sh
set -eu

# Ensure persistent FAISS directory exists when cloud volumes mount at /app/data
mkdir -p "${FAISS_INDEX_DIR:-/app/data/faiss_index}"

# Run Alembic schema migrations cleanly before serving traffic
if [ "${RUN_MIGRATIONS_ON_START:-true}" = "true" ]; then
    alembic upgrade head
fi

# Start Uvicorn in production mode (no --reload; trusts Render proxy forwarded IPs)
exec uvicorn app.main:app \
    --host 0.0.0.0 \
    --port "${PORT:-8000}" \
    --no-access-log \
    --proxy-headers \
    --forwarded-allow-ips="${FORWARDED_ALLOW_IPS:-*}"
