# VoiceMart AI — Monitoring & Observability

## 1. Structured Application Logging
`backend/app/core/logging.py` formats logs on `stdout` as single-line JSON:
- Fields: `timestamp`, `level`, `logger`, `message`, `request_id`, `method`, `path`, `status_code`, `duration_ms`.
- Secret scrubber (`scrub_sensitive_text`) redacts API keys (`AIza...`), JWT Bearer headers, and PostgreSQL credentials (`postgresql://user:pass@`).
- Request/response bodies, passwords, and raw private conversation transcripts are NOT logged in HTTP access logs.

## 2. Operational Metrics Tracked (`app/core/metrics.py`)
`OperationalMetrics` records in-process operational indicators exposed safely via `GET /api/v1/health`:
- `total_requests`, `server_error_count`, `error_rate_pct`, `avg_latency_ms`
- `gemini_calls`, `gemini_failures` (updated inside `GeminiService._call_with_retry`)
- `rag_retrievals` (updated inside `RetrievalService.retrieve`)
- `checkout_attempts`, `checkout_failures` (updated inside `order_service.checkout_cart`)
- `catalog_syncs`

## 3. Health & Readiness Endpoints
- **`GET /api/v1/health`**: Returns `200 OK` with `database_connected`, `gemini_configured`, `faiss_index` health snapshot (`corrupted`, `vector_count`, `index_version`, `model_name`), and `metrics`.
- **`GET /api/v1/health/ready`**: Returns `200 OK` when PostgreSQL responds to `SELECT 1`, or `503 Service Unavailable` when PostgreSQL is unreachable (used by Docker `HEALTHCHECK` and cloud load balancers).

## 4. Incident Triage Matrix
| Alert Condition | Check Endpoint / Log Signal | Action |
| :--- | :--- | :--- |
| DB Outage | `/api/v1/health/ready` returns `503` | Inspect managed PostgreSQL status, firewall/security group, `DB_SSL_MODE`, and pool limits (`DB_POOL_SIZE`). |
| Gemini Errors / Rate Limits | `gemini_failures` increments; `gemini_rate_limited` / `gemini_timeout` logs | Inspect Google AI Studio quota; verify `GEMINI_API_KEY`; deterministic catalog fallback remains active. |
| FAISS Index Corruption | `faiss_index.corrupted == true` or `vector_count == 0` | Run `RagIndexManager.verify_or_rebuild(db)` or `POST /api/v1/admin/catalog/rag-rebuild` (admin) to rebuild cleanly from PostgreSQL. |
| Elevated Checkout Failures | `checkout_failures` increments; `ORDER` / `402` / `409` logs | Inspect product stock availability or simulated payment failure payloads. |
