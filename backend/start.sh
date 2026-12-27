#!/bin/sh
set -eu

# Run Alembic schema migrations cleanly before serving traffic
if [ "${RUN_MIGRATIONS_ON_START:-true}" = "true" ]; then
    alembic upgrade head
fi

# Start Uvicorn in production mode (no --reload; respects platform PORT)
exec uvicorn app.main:app \
    --host 0.0.0.0 \
    --port "${PORT:-8000}" \
    --no-access-log \
    --proxy-headers
