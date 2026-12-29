# VoiceMart AI Backend — Production Multi-Stage Image
FROM python:3.11-slim AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /build
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential libpq-dev \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt ./
RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --upgrade pip \
    && /opt/venv/bin/pip install -r requirements.txt

# Runtime Stage
FROM python:3.11-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH" \
    ENVIRONMENT="production" \
    DEBUG="false" \
    FAISS_INDEX_DIR="/app/data/faiss_index"

RUN apt-get update \
    && apt-get install -y --no-install-recommends libpq5 libgomp1 \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 voicemart \
    && useradd --uid 10001 --gid voicemart --shell /usr/sbin/nologin --create-home voicemart

WORKDIR /app
COPY --from=builder /opt/venv /opt/venv
COPY alembic.ini ./alembic.ini
COPY alembic ./alembic
COPY app ./app
COPY static ./static
COPY start.sh ./start.sh

RUN mkdir -p /app/data/faiss_index \
    && sed -i 's/\r$//' /app/start.sh \
    && chmod +x /app/start.sh \
    && chown -R voicemart:voicemart /app

USER voicemart

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD python -c "import os, urllib.request, sys; p = os.environ.get('PORT', '8000'); r = urllib.request.urlopen(f'http://127.0.0.1:{p}/api/v1/health/ready', timeout=4); sys.exit(0 if r.status == 200 else 1)"

CMD ["./start.sh"]
