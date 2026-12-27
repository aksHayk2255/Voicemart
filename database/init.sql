-- Local PostgreSQL initialization script for VoiceMart AI
-- Run as a PostgreSQL superuser before executing `alembic upgrade head`.

SELECT 'CREATE DATABASE voicemart_ai'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'voicemart_ai')\gexec
