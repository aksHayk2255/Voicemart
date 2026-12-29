# VoiceMart AI — Environment Variables & Privacy Reference

## 1. Backend Environment Variables

| Variable | Required in Prod | Default (Dev) | Purpose |
| :--- | :--- | :--- | :--- |
| `ENVIRONMENT` | Yes | `development` | Set `production` to enforce strict secret/CORS/DB validation and disable debug mode |
| `DEBUG` | Yes | `false` | Forced `false` when `ENVIRONMENT=production` |
| `EXPOSE_DOCS_IN_PRODUCTION` | Recommended | `false` | Controls `/api/v1/docs` and `/api/v1/openapi.json` exposure in production |
| `LOG_LEVEL` | Recommended | `INFO` | JSON stdout logging level |
| `DATABASE_URL` | Yes | localhost Postgres | Neon Free / Managed PostgreSQL URL (`postgres://` / `postgresql://` auto-normalized to `postgresql+psycopg://`) |
| `DB_SSL_MODE` | Recommended | `""` | Set `require` / `verify-full` for SSL PostgreSQL connections |
| `DB_POOL_SIZE` / `DB_MAX_OVERFLOW` | Recommended | `20` / `10` (`3` / `2` on Render Free) | SQLAlchemy connection pool bounds |
| `AUTO_SEED_EMPTY_DB` | Optional | `false` (`true` on Render Free) | Seeds catalog & curated docs once if `products` count is `0` |
| `REBUILD_FAISS_ON_START` | Optional | `false` (`true` on Render Free) | Rebuilds ephemeral FAISS index cleanly from PostgreSQL on cold boot |
| `EMBEDDING_PROVIDER` | Recommended | `auto` (`local` on Render) | Embedding backend (`local`, `gemini`, `sentence_transformers`, `auto`) |
| `JWT_SECRET_KEY` | Yes | `CHANGE_ME_IN_ENV` | Cryptographic secret `>=32` chars (blocked in production if weak/placeholder) |
| `JWT_ALGORITHM` | Yes | `HS256` | JWT signing algorithm |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | Yes | `60` | Access token lifetime |
| `CORS_ORIGINS` | Yes | `http://localhost,http://10.0.2.2` | Explicit HTTPS origins (wildcard `*` rejected in production) |
| `GEMINI_API_KEY` | Optional/Rec | `""` | Server-only Google Gemini API key (never exposed to Flutter) |
| `GEMINI_MODEL` | Yes | `gemini-2.5-flash` | Gemini model ID |
| `GEMINI_TIMEOUT_SECONDS` / `GEMINI_MAX_RETRIES` | Recommended | `20.0` / `2` | Bounded Gemini timeout & backoff retries |
| `FAISS_INDEX_DIR` | Yes | `data/faiss_index` | Persistent disk directory (`/app/data/faiss_index` in container/cloud) |
| `RATE_LIMIT_ENABLED` | Recommended | `true` | Enables sliding-window rate limits on login, register, assistant, catalog import, checkout |
| `USER_DATA_RETENTION_DAYS` | Recommended | `365` | Configured retention window reported in `/api/v1/users/me/data-summary` |

## 2. Privacy & Data Management Endpoints

- `GET /api/v1/users/me/data-summary` — returns authenticated user's session, message, cart, order, and retention summary without exposing other users' data.
- `DELETE /api/v1/users/me/preferences/recommendations` — clears personalized category/brand signals.
- `DELETE /api/v1/users/me` — verifies user password + `confirm_deletion=true`, then atomically purges user account, preferences, conversations, cart, and order records.
