# VoiceMart AI

VoiceMart AI is an AI-powered, voice-first shopping assistant built especially for blind and visually impaired shoppers, while also supporting conventional visual shopping.

> **Current Milestone:** v1.0.0 — Production Release Hardening, Zero-Cost Render + Neon Deployment & Public Android APK Distribution.

## Project Structure

```text
VoiceMart-AI/
├── mobile/      # Flutter Android application (Material 3, TTS, STT, TalkBack, Secure Storage)
├── backend/     # Python FastAPI backend + SQLAlchemy + Alembic + PostgreSQL 17
├── database/    # PostgreSQL setup scripts and schema notes
└── docs/        # Architecture and physical-device testing checklist
```

## Technology Stack

- **Mobile:** Flutter, Dart, Material Design 3, `flutter_tts`, `speech_to_text`, `flutter_secure_storage`, `http`, Android TalkBack semantics
- **Backend:** Python 3.11+, FastAPI, Pydantic, SQLAlchemy 2.0, Alembic, PyJWT, Argon2 (`argon2-cffi`), Google Gen AI SDK (`google-genai`)
- **Database:** PostgreSQL 17
- **AI & Orchestration:** Google Gemini API (`google-genai`, default `gemini-2.5-flash`), LangGraph `StateGraph` (`langgraph`), FAISS CPU (`faiss-cpu`) + `numpy` RAG vector index (`local-semantic-v1` / optional `gemini-embedding-001` & `sentence-transformers`)

---

## Backend & PostgreSQL Setup

### 1. Start PostgreSQL 17 & Create Database
Ensure PostgreSQL 17 is running on port `5432` (for local installation at `C:\Users\aksha\postgresql\17`):
```powershell
pg_ctl -D "C:\Users\aksha\postgresql\data" -l "C:\Users\aksha\postgresql\postgres.log" start
```
Create the `voicemart_ai` database using `database/init.sql` if not already initialized.

### 2. Environment Configuration
Copy `.env.example` to `VoiceMart-AI/backend/.env` and configure:
- `DATABASE_URL` (e.g., `postgresql+psycopg://postgres:<DB_PASSWORD>@localhost:5432/voicemart_ai`)
- `JWT_SECRET_KEY` (strong random secret — never commit real secrets)
- `CORS_ORIGINS` (e.g., `http://localhost,http://10.0.2.2`)
- `GEMINI_API_KEY` (Google Gemini API key from [Google AI Studio](https://aistudio.google.com/apikey) — kept strictly on the backend, never embedded in Flutter)
- `GEMINI_MODEL` (default `gemini-2.5-flash`)
- `GEMINI_TIMEOUT_SECONDS` (default `20`), `GEMINI_MAX_RETRIES` (default `2`), `ASSISTANT_MAX_HISTORY_MESSAGES` (default `12`)
- `AGENT_MAX_ITERATIONS` (default `10`), `AGENT_MAX_BUDGET_RETRIES` (default `1`), `AGENT_TIMEOUT_SECONDS` (default `25`)

### 3. Install Dependencies, Apply Alembic Migrations & Seed Catalog
```powershell
cd VoiceMart-AI\backend
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\alembic.exe upgrade head
.\.venv\Scripts\python.exe -m app.database.seed
```
`app.database.seed` is idempotent and seeds 5 categories (`Furniture`, `Electronics`, `Lighting`, `Home Appliances`, `Accessories`) and 45 realistic INR products into PostgreSQL without creating duplicates on repeated runs.

### 4. Start FastAPI Server
```powershell
cd VoiceMart-AI\backend
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```
- Health Check: `GET http://127.0.0.1:8000/api/v1/health`
- Swagger UI: `http://127.0.0.1:8000/api/v1/docs`

---

## Flutter Mobile Setup & Networking

### Install Dependencies & Run Tests
```powershell
cd VoiceMart-AI\mobile
flutter pub get
flutter analyze
flutter test
```

### Connecting to Backend
The API base URL is configured via `--dart-define=API_BASE_URL=...`:

- **Android Emulator (default):**
  ```powershell
  flutter run
  # Uses default http://10.0.2.2:8000/api/v1
  ```
- **Physical Android Device (same Wi-Fi / LAN):**
  ```powershell
  flutter run -d <DEVICE_ID> --dart-define=API_BASE_URL=http://<YOUR_PC_LAN_IP>:8000/api/v1
  ```
- **Physical Android Device (USB with ADB port forwarding):**
  ```powershell
  adb reverse tcp:8000 tcp:8000
  flutter run -d <DEVICE_ID> --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
  ```

---

## Authentication & Preferences API Reference

All endpoints are prefixed with `/api/v1`. Protected routes require `Authorization: Bearer <access_token>`.

### `POST /api/v1/auth/register`
Creates a user with an Argon2id password hash and default accessibility preferences (`201 Created`).

Example request:
```json
{
  "full_name": "Aarav Sharma",
  "email": "aarav@example.com",
  "phone_number": "+91 98765 43210",
  "password": "ExamplePassword123",
  "operating_mode": "blind_accessibility"
}
```

Example response (`201`):
```json
{
  "access_token": "<jwt-access-token>",
  "token_type": "bearer",
  "expires_in": 3600,
  "user": {
    "id": "00000000-0000-0000-0000-000000000001",
    "email": "aarav@example.com",
    "full_name": "Aarav Sharma",
    "phone_number": "+91 98765 43210",
    "is_active": true,
    "is_verified": false,
    "preference": {
      "operating_mode": "blind_accessibility",
      "preferred_language": "en-IN",
      "speech_rate": 0.5,
      "voice_feedback_enabled": true,
      "auto_speak_screens": true,
      "high_contrast_enabled": true,
      "theme_mode": "system"
    }
  }
}
```

### `POST /api/v1/auth/login`
Verifies email and password and returns a signed JWT (`200 OK`, `401 Unauthorized` on bad credentials).

### `GET /api/v1/auth/me`
Validates the Bearer JWT and returns the authenticated `UserRead` profile (`200 OK`, `401 Unauthorized` on missing/invalid/expired token).

### `GET /api/v1/users/me/preferences` & `PUT /api/v1/users/me/preferences`
Reads and updates persisted `operating_mode`, `preferred_language`, `speech_rate`, `voice_feedback_enabled`, `auto_speak_screens`, `high_contrast_enabled`, and `theme_mode` in PostgreSQL.

> **Stateless JWT Logout Note:** Logout is handled client-side by deleting the JWT from `flutter_secure_storage`. Server-side token revocation/blocklisting is not used in this stateless JWT phase.

---

## Product Catalog Schema & API Reference (Phase 6)

### Database Structure (`0003_catalog_and_user_role`)
- **`users`**: Adds `role` (`customer` default, `admin`) with check constraint `ck_users_role`. Public registration always creates `customer` accounts.
- **`categories`**: `id` (UUID), `name`, `slug`, `description`, `image_url`, `is_active`, `created_at`, `updated_at`.
- **`products`**: `id` (UUID), `sku`, `name`, `brand`, `description`, `price`, `discount_price`, `currency`, `stock_quantity`, `image_url`, `rating` (nullable), `review_count`, `is_active`, `is_featured`, `category_id` (FK -> `categories.id`), `attributes` (JSONB), `spoken_summary`, `created_at`, `updated_at`.

### Public Catalog Endpoints
- `GET /api/v1/products?page=1&page_size=20&category_id=...&search=...&min_price=...&max_price=...&sort_by=price&sort_order=asc&in_stock=true` — Paginated, filtered, and sorted product listing.
- `GET /api/v1/products/{product_id}` — Full product details (`404 Not Found` for unknown or invalid IDs).
- `GET /api/v1/products/search?q=laptop` — PostgreSQL `ILIKE` search across product name, brand, description, and category name.
- `GET /api/v1/products/categories` — Lists active product categories.
- `GET /api/v1/products/categories/{category_id}/products` — Paginated products within a category.
- `GET /api/v1/products/featured` — Featured products sorted by creation date / popularity flags in PostgreSQL.

Example product query:
```powershell
curl "http://127.0.0.1:8000/api/v1/products?search=laptop&max_price=50000&sort_by=price&sort_order=asc"
```

### Product Administration (Admin Role Required)
Protected endpoints return `401 Unauthorized` without a valid JWT and `403 Forbidden` for `customer` accounts:
- `POST /api/v1/products` — Create product
- `PUT /api/v1/products/{product_id}` — Update product
- `PATCH /api/v1/products/{product_id}/stock` — Update `stock_quantity`
- `DELETE /api/v1/products/{product_id}` — Soft-deactivate product (`is_active=false`)
- `POST /api/v1/products/categories` & `PUT /api/v1/products/categories/{category_id}` — Create/update categories

To promote a local test account to administrator in PostgreSQL:
```sql
UPDATE users SET role = 'admin' WHERE email = 'admin@example.com';
```

### Running Backend Tests
```powershell
cd VoiceMart-AI\backend
.\.venv\Scripts\python.exe -m pytest -v
```

---

## Gemini AI Assistant & Conversation Memory (Phase 7)

### Obtaining & Configuring a Gemini API Key
1. Sign in to [Google AI Studio](https://aistudio.google.com/apikey) and generate a Gemini API key under your Google Cloud project.
2. Add the key to `VoiceMart-AI/backend/.env` (never commit `.env` or embed keys in Flutter):
   ```env
   GEMINI_API_KEY="YOUR_REAL_GEMINI_API_KEY"
   GEMINI_MODEL="gemini-2.5-flash"
   GEMINI_TIMEOUT_SECONDS=20
   GEMINI_MAX_RETRIES=2
   ASSISTANT_MAX_HISTORY_MESSAGES=12
   ```
3. Restart FastAPI. When `GEMINI_API_KEY` is missing or left as a template placeholder, `POST /api/v1/assistant/chat` explicitly returns HTTP `503` (`gemini_not_configured`) and the Flutter app switches cleanly to an explicitly labeled local fallback mode rather than claiming AI processing succeeded.

### Conversation Persistence (`0004_conversation_persistence`)
- **`shopping_sessions`**: Stores `id`, `user_id`, `status`, `mode`, `initial_prompt`, `total_budget`, `currency`, and `active_requirements` JSON so follow-up turns (such as `"Only show ASUS"` after `"Find laptops under ₹50,000"`) retain category and budget filters.
- **`conversation_messages`**: Stores user and assistant turns (`role`, `content`, `language`, `intent`, `structured_payload`, timestamps) scoped strictly by `user_id` and bounded to `ASSISTANT_MAX_HISTORY_MESSAGES`.

### Assistant API Endpoints (JWT Required)
- `POST /api/v1/assistant/chat` — Extracts validated shopping requirements with Gemini, grounds products in PostgreSQL via `ProductService`, and generates a concise spoken/screen-reader-ready summary referencing **only** real database items.
- `GET /api/v1/assistant/sessions` — Lists persisted conversation sessions belonging to the authenticated user.
- `GET /api/v1/assistant/sessions/{session_id}` — Returns bounded message history for one user-owned session (`404` for unknown or cross-user IDs).

Example request (`POST /api/v1/assistant/chat`):
```json
{
  "message": "I need a chair, table and lamp under ₹10,000.",
  "session_id": null,
  "language": "en-IN"
}
```

Example response (`200 OK`):
```json
{
  "session_id": "00000000-0000-0000-0000-000000000010",
  "message": "I found ComfortMesh Ergonomic Study Chair (₹3,200), Nordic Oak Study Table (₹4,800), and LumiTouch Warm LED Desk Lamp (₹1,500) totaling ₹9,500, leaving ₹500 in your ₹10,000 budget.",
  "intent": "shopping_request",
  "requires_clarification": false,
  "clarification_question": null,
  "products": [],
  "metadata": {
    "model": "gemini-2.5-flash",
    "grounded_product_count": 3,
    "estimated_matched_total": "9500.00",
    "remaining_budget": "500.00",
    "history_message_count": 2,
    "source": "gemini"
  }
}
```

### Assistant Error Codes
- `503 gemini_not_configured` — Missing, placeholder, or rejected `GEMINI_API_KEY`.
- `429 gemini_rate_limited` — Upstream Gemini quota/rate limit exceeded after retries.
- `504 gemini_timeout` — Gemini API request exceeded configured timeout after retries.
- `502 gemini_invalid_output` — Gemini returned malformed JSON or schema-invalid data.
- `503 gemini_unavailable` — Upstream Gemini service or network unavailable.

---

## LangGraph Multi-Agent Orchestration (Phase 8)

Detailed architecture diagram and state schema are documented in [docs/langgraph_architecture.md](docs/langgraph_architecture.md).

- **Orchestrator Package (`backend/app/agents/`)**:
  - `state.py` defines `AgentGraphState` (`TypedDict`) holding `user_id`, `session_id`, conversation history, requirements, `Decimal`-string budgets, candidates, `selected_products`, `comparison_results`, `budget_analysis`, `recommendations`, errors, clarification flags, and bounded step/retry counters.
  - `graph.py` compiles a `StateGraph` across 7 modular nodes under `backend/app/agents/nodes/`: `IntentAgent`, `RequirementAgent`, `ProductSearchAgent`, `ComparisonAgent`, `BudgetAgent`, `RecommendationAgent`, and `ResponseAgent`.
- **Conditional Routing & Cost Control**:
  - Clarification or help turns skip product search and budget evaluation (`intent_agent -> requirement_agent -> response_agent`).
  - Simple unbudgeted single-item searches short-circuit past comparison and optimization nodes (`... -> product_search_agent -> response_agent`).
  - Multi-item / over-budget plans trigger deterministic `Decimal` analysis in `BudgetAgent` and up to `AGENT_MAX_BUDGET_RETRIES` optimization cycles via `RecommendationAgent` over real PostgreSQL candidates before hitting `AGENT_MAX_ITERATIONS`.
- **Verification Commands:**
  ```powershell
  cd VoiceMart-AI\backend
  .\.venv\Scripts\python.exe -m pytest -v

  cd ..\mobile
  flutter pub get
  flutter analyze
  flutter test
  ```

---

## Persistent Cart, Checkout & Order Management (Phase 9)

Complete database schema, transaction flow, and API specifications are documented in [docs/database_and_checkout.md](docs/database_and_checkout.md).

### Migration (`0005_persistent_cart_and_orders`)
- Adds `shopping_carts` (one active cart per user) and `cart_items` (`product_id`, `quantity`, PostgreSQL-derived `unit_price`).
- Extends `orders` (`order_number`, `subtotal`, `discount`, `payment_method`, `payment_status`, `recipient_name`, `phone_number`, `idempotency_key`) and `order_items` (`product_name_snapshot`).
- All prices and totals are computed strictly from PostgreSQL catalog records; client-submitted prices are never trusted.

### Cart & Order Endpoints (JWT Required)
- `GET /api/v1/cart` & `GET /api/v1/cart/summary` — Active user cart and server-calculated totals/discounts.
- `POST /api/v1/cart/items`, `PUT /api/v1/cart/items/{item_id}`, `DELETE /api/v1/cart/items/{item_id}`, `DELETE /api/v1/cart`.
- `POST /api/v1/orders/checkout` — Row-locked (`SELECT ... FOR UPDATE`), idempotent checkout supporting `cash_on_delivery` (`cod_pending`) and `simulated_online_payment` (`simulated_success` / `failed`, no real money).
- `GET /api/v1/orders`, `GET /api/v1/orders/{order_id}`, `POST /api/v1/orders/{order_id}/cancel` (restores inventory stock atomically).

### LangGraph Voice Cart & Order Intents
`IntentAgent` and `CartOrderAgent` (`backend/app/agents/nodes/cart_order_agent.py`) execute authenticated cart and order commands (`add_to_cart`, `remove_from_cart`, `update_cart_quantity`, `view_cart`, `cart_total`, `checkout`, `order_history`, `order_status`, `cancel_order`) with contextual item resolution (`"Add this chair to my cart"`, `"Add two lamps"`, `"Remove the table"`) and an explicit confirmation gate before placing orders (`"Yes, confirm order"`).

### Testing Documentation
- **Backend:** `app/tests/test_cart_and_orders.py` verifies cart persistence, price manipulation resistance, discount/total arithmetic, COD & simulated online payment checkout, stock locking, `idempotency_key` deduplication, cross-user isolation, stock-restoring cancellation, and end-to-end LangGraph voice cart/checkout flows.
- **Flutter:** `mobile/test/cart_orders_integration_test.dart` verifies authenticated cart sync, quantity/delete actions, Blind Accessibility Mode spoken confirmation dialog before checkout, simulated payment failure recovery, `OrderDetailsScreen` cancellation, and voice assistant order-history navigation.

---

## Intelligent RAG & Personalized Recommendation Engine (Phase 10)

Detailed design docs: [docs/rag_architecture.md](docs/rag_architecture.md), [docs/recommendation_engine.md](docs/recommendation_engine.md), and [docs/embedding_and_indexing.md](docs/embedding_and_indexing.md).

### Migration (`0006_rag_and_personalization`) & Seeding
- Adds `product_knowledge_documents` (verified guides & catalog notices with traceable `source` / `source_type` / `version`) and `user_recommendation_preferences` (non-sensitive explicit preferences separated from read-only order context).
- Seed verified knowledge docs & rebuild FAISS index (`dimension=384`, persisted to `backend/data/faiss_index/`):
  ```powershell
  cd VoiceMart-AI\backend
  .\.venv\Scripts\alembic.exe upgrade head
  .\.venv\Scripts\python.exe -m app.database.seed_knowledge
  .\.venv\Scripts\python.exe -c "from app.database.session import SessionLocal; from app.rag import RagIndexManager; db=SessionLocal(); print(RagIndexManager().rebuild_index(db)); db.close()"
  ```

### Recommendation & Personalization Endpoints (JWT Required)
- `GET /api/v1/recommendations` — Personalized PostgreSQL-grounded recommendations.
- `POST /api/v1/recommendations/search` — Semantic FAISS vector search with budget, category, brand, and personalization flags.
- `GET /api/v1/recommendations/{product_id}/explanation` — Grounded recommendation explanation, verified specs, missing spec disclosure, limitations, and provenance citations.
- `GET /api/v1/products/{product_id}/similar` — Semantically similar catalog products via FAISS.
- `GET / PUT / DELETE /api/v1/users/me/preferences/recommendations` — Inspect, save, or reset personalized recommendation preferences.
- `GET /api/v1/knowledge`, plus Admin (`require_admin`) `POST / PUT / DELETE /api/v1/knowledge` and `POST /api/v1/knowledge/rebuild-index`.

### Testing Documentation
- **Backend:** `app/tests/test_rag_and_recommendations.py` verifies document chunking, configurable embeddings + caching, FAISS persistence/dedup/rebuild, semantic retrieval & budget filtering, missing specification honesty, personalization isolation & reset, prompt-injection sanitization, admin RBAC, PostgreSQL fallback on FAISS failure, and end-to-end LangGraph RAG workflows.
- **Flutter:** `mobile/test/recommendations_test.dart` verifies personalized recommendations on `HomeScreen`, grounded explanations & similar products on `ProductDetailsScreen`, Blind Accessibility Mode `Repeat`/`Next`/`Previous`/`Explain`/`Compare`/`Add Recommended` actions on `VoiceAssistantScreen`, and personalization reset on `SettingsScreen`.

---

## Real-Time Product Intelligence & External Catalog Integration (Phase 11)

Detailed design docs: [docs/catalog_integration.md](docs/catalog_integration.md), [docs/product_data_quality.md](docs/product_data_quality.md), [docs/price_tracking.md](docs/price_tracking.md), and [docs/catalog_sync.md](docs/catalog_sync.md).

### Migration (`0007_catalog_intelligence`)
- Adds `brands`, `product_variants`, `external_catalog_sources`, `product_external_mappings`, `catalog_import_jobs`, `product_price_observations`, `product_review_summaries`, and `admin_audit_logs`.

### Catalog Intelligence Endpoints
- `GET /api/v1/products/brands`, `GET /api/v1/products/{product_id}/variants`
- `GET /api/v1/products/{product_id}/price-history` — Historical observations & freshness TTL status (`fresh` / `stale` / `unverified`).
- `GET /api/v1/products/{product_id}/reviews` — Verified review analytics (`data_status="unavailable"` when unreviewed).
- `GET /api/v1/products/{product_id}/intelligence` — Enriched specs, missing specification disclosure, variants, quality score, freshness, and reviews.
- `POST /api/v1/products/compare` — Side-by-side comparison matrix across 2–5 products with budget fit and missing spec warnings.
- **Admin Dashboard & Import/Sync (`require_admin`):**
  - `POST /api/v1/admin/catalog/brands`, `POST /api/v1/admin/catalog/products/{product_id}/variants`, `PUT /api/v1/admin/catalog/variants/{variant_id}`
  - `POST /api/v1/admin/catalog/imports/csv`, `POST /api/v1/admin/catalog/imports/json`, `POST /api/v1/admin/catalog/imports/json-file`
  - `POST /api/v1/admin/catalog/sources`, `POST /api/v1/admin/catalog/sync/{provider_key}`
  - `GET /api/v1/admin/catalog/imports`, `/duplicates`, `/data-quality`, `/sync-status`, `/audit-logs`, `/providers`
  - `POST /api/v1/admin/catalog/sync-rag` — Incremental FAISS sync for changed/added catalog items.

### Testing Documentation
- **Backend:** `app/tests/test_catalog_intelligence.py` verifies sanitized CSV/JSON imports, upload type/size limits, exact-SKU deduplication vs non-destructive duplicate candidate flagging, conservative spec enrichment & data quality reports, price history TTL freshness, honest unverified review responses, incremental FAISS synchronization, side-by-side comparisons, LangGraph `price_history_inquiry`, admin RBAC, and audit logging.
- **Flutter:** `mobile/test/catalog_intelligence_test.dart` verifies `ProductDetailsScreen` freshness badges, variants, missing specification alerts, price history + honest review status, `ProductComparisonScreen`, and Blind Mode spoken announcements.

---

## Public Android APK Release & Distribution

VoiceMart AI v1.0.0 is configured for public APK distribution via **GitHub Releases** and **GitHub Pages** outside the Google Play Store:
- **Public Distribution Page:** `https://akshayk2255.github.io/Voicemart/distribution/` ([docs/distribution/index.html](docs/distribution/index.html))
- **GitHub Release (`v1.0.0`):** `https://github.com/aksHayk2255/Voicemart/releases/tag/v1.0.0`
- **Production Backend API:** `https://voicemart-ai-backend-ijmm.onrender.com/api/v1` ([mobile/config/production.json](mobile/config/production.json))
- **APK SHA-256 Checksum:** `5b13d00bf4fde62d89e6fb14db29ebdb966993b43751a4a589fabc88a0e111a6` ([voicemart-ai-v1.0.0-release.apk.sha256](docs/distribution/voicemart-ai-v1.0.0-release.apk.sha256))
- **Production Configuration:** Enforced in release builds by `AppConstants.isAllowedProductionUrl` (HTTPS only; `localhost`, `10.0.2.2`, and temporary tunnels blocked in release mode).
- **Android Hardening:** [AndroidManifest.xml](mobile/android/app/src/main/AndroidManifest.xml) disables cleartext traffic (`usesCleartextTraffic="false"`), sets `allowBackup="false"`, and enforces [network_security_config.xml](mobile/android/app/src/main/res/xml/network_security_config.xml); [build.gradle.kts](mobile/android/app/build.gradle.kts) requires release keystore signing (`key.properties` / `upload-keystore.jks`, never committed) and enables R8 shrinking with [proguard-rules.pro](mobile/android/app/proguard-rules.pro).
- **Installation Guide:** See [INSTALLATION.md](INSTALLATION.md) and [docs/android_release.md](docs/android_release.md).

---

## Production Hardening, Cloud Deployment & DevOps (Phase 12)

Production documentation:
- [docs/production_architecture.md](docs/production_architecture.md)
- [docs/deployment_guide.md](docs/deployment_guide.md)
- [docs/security_audit.md](docs/security_audit.md)
- [docs/monitoring.md](docs/monitoring.md)
- [docs/database_backup_restore.md](docs/database_backup_restore.md)
- [docs/android_release.md](docs/android_release.md)
- [docs/environment_variables.md](docs/environment_variables.md)

### Docker & Cloud Deployment Quick Commands
```powershell
# Local Docker development (PostgreSQL 17 + Backend + Persistent FAISS Volume)
docker compose up -d --build

# PostgreSQL backup & verification restore to separate test DB
.\backend\.venv\Scripts\python.exe database\backup_restore.py backup --database-url "$env:DATABASE_URL" --output "database\backups\voicemart.dump"
.\backend\.venv\Scripts\python.exe database\backup_restore.py restore --database-url "postgresql+psycopg://postgres:<PASS>@localhost:5432/voicemart_ai_restore_test" --input "database\backups\voicemart.dump" --recreate-db

# Flutter Android Signed Release APK using mobile/config/production.json
cd mobile
flutter build apk --release --dart-define-from-file=config/production.json
flutter build appbundle --release --dart-define-from-file=config/production.json
```
