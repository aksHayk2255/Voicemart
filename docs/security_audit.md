# VoiceMart AI — Production Security Audit

## 1. Audited Controls & Hardening Applied

| Control | Implementation | Verification Status |
| :--- | :--- | :--- |
| **Password Hashing** | Argon2id (`argon2-cffi` via `core/security.py`) | Verified via auth tests |
| **JWT Auth & Expiry** | PyJWT `HS256`, required `sub`/`exp`/`iat` claims, configurable `ACCESS_TOKEN_EXPIRE_MINUTES` | Verified (401 on expired/invalid tokens) |
| **Production Secret Validation** | `Settings.validate_production_constraints` blocks `ENVIRONMENT=production` startup if `JWT_SECRET_KEY` < 32 chars or placeholder | Verified in `test_production_hardening.py` |
| **Authorization & RBAC** | `get_current_user` active check + `require_admin` RBAC on `/admin/catalog/*` & catalog mutation endpoints | Verified (403 for customers) |
| **User Data Isolation** | Cart, orders, shopping sessions, personalized preferences, and `DELETE /users/me` strictly filter by `current_user.id` | Verified across API suites |
| **SQL Injection Protection** | Parameterized SQLAlchemy 2.0 ORM queries throughout (`select`, `bindparam`) | Reviewed across services |
| **File Upload Validation** | `validate_import_upload` enforces allowed extensions (`.csv`, `.json`) and 2 MB size cap (`413` on oversize) | Verified in `test_catalog_intelligence.py` |
| **Rate Limiting** | `SlidingWindowRateLimiter` protects `/auth/login`, `/auth/register`, `/assistant/chat`, `/admin/catalog/import|sync`, `/orders/checkout` (`429` + `Retry-After`) | Verified in `test_production_hardening.py` |
| **CORS & Security Headers** | Production blocks `*` CORS; restricts methods/headers; sets `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Cache-Control: no-store` | Verified in `test_production_hardening.py` |
| **HTTPS / Cleartext Policy** | `mobile/android/app/src/main/AndroidManifest.xml` enforces `usesCleartextTraffic="false"` (debug override restricted to `src/debug/AndroidManifest.xml`) | Audited & updated |
| **Sensitive Logging** | `scrub_sensitive_text` strips `AIza...`, `Bearer ...`, `postgresql+psycopg://user:pass@`, and secret JSON keys | Verified in `test_production_hardening.py` |
| **Prompt Injection via RAG** | `sanitize_untrusted_text` strips imperative override directives; PostgreSQL remains sole price/stock authority | Verified in `test_rag_and_recommendations.py` |
| **Checkout Idempotency & Payment** | `UniqueConstraint(user_id, idempotency_key)` + `SELECT ... FOR UPDATE`; payments strictly simulated (`simulated_online_payment` / `cash_on_delivery`) | Verified in `test_cart_and_orders.py` |

## 2. Residual Production Operator Responsibilities
1. Store `JWT_SECRET_KEY`, `DATABASE_URL`, `GEMINI_API_KEY`, and Android signing keystores exclusively in secret managers / GitHub Secrets.
2. Enforce TLS 1.2+ at cloud ingress and PostgreSQL SSL (`sslmode=require`).
3. Deploy multi-worker setups behind a shared Redis/ingress rate limiter if scaling beyond 1 Uvicorn worker.
