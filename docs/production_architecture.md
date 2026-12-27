# VoiceMart AI — Production Architecture

## System Topology

```text
Flutter Android App (HTTPS, Release Signing, usesCleartextTraffic=false)
        │
        │ HTTPS / TLS 1.2+ (JWT Bearer + X-Request-ID + Idempotency-Key)
        ▼
Cloud Reverse Proxy / Edge TLS (Render HTTPS Ingress)
        │
        ▼
FastAPI Backend Container (Non-root Python 3.11 + Uvicorn, No --reload)
  ├── Security Middleware (Rate Limiter, Security Headers, JSON Logging)
  ├── Auth & Privacy Service (Argon2id + PyJWT + Account Deletion)
  ├── LangGraph Agents & Gemini Service (Timeouts, Retries, Fallbacks)
  ├── RAG & FAISS Index Manager ──────► Persistent Disk Volume (/app/data/faiss_index)
  ├── Product Catalogue & Intelligence
  └── Cart & Transactional Checkout
        │
        │ SQLAlchemy QueuePool + SSL (sslmode=require)
        ▼
Managed PostgreSQL 17 Database (Authoritative Store + Automated Daily Backups)
```

## Storage & Authoritative Boundaries

1. **Authoritative Product & Order Store (PostgreSQL 17)**:
   - Stores users, accessibility preferences, categories, products, variants, price history, shopping carts, orders (with immutable line snapshots), order items, shopping sessions, conversation history, and catalog audit logs.
   - Product prices and stock quantities are NEVER cached in FAISS or trusted from the Flutter client; checkout locks product rows (`SELECT ... FOR UPDATE`) cleanly inside PostgreSQL transactions.
2. **Vector Index Storage (Persistent Volume / Disk)**:
   - FAISS (`index.faiss` and `metadata.json`) resides on an external persistent disk mounted at `/app/data/faiss_index`.
   - Indexes survive container restarts and deployment replacements, use atomic file replacement (`*.tmp`), detect version/dimension/vector-count mismatches, and rebuild cleanly from PostgreSQL via `RagIndexManager.verify_or_rebuild(db)` or `rebuild_index(db)`.
3. **Stateless Mobile Client (Flutter Android)**:
   - Stores only the JWT token in Android Keystore-backed `flutter_secure_storage` and UI preferences (`SharedPreferences`).
   - `GEMINI_API_KEY`, `DATABASE_URL`, and `JWT_SECRET_KEY` remain strictly server-side.
