# VoiceMart AI — Database Foundation

VoiceMart AI uses **PostgreSQL** managed via **SQLAlchemy 2.0** models and **Alembic** migrations located in `../backend/alembic/`.

## Core Tables (Phase 1)

- `users` — Account credentials & status
- `user_preferences` — Accessibility mode, speech rate, language, budget defaults
- `categories` — Hierarchical product categories
- `products` — Product catalog including `spoken_summary` for audio-first navigation
- `shopping_sessions` — Voice/visual shopping session state, budget targets & active requirements
- `conversation_messages` — Multi-turn user/assistant message history scoped to session/user
- `shopping_carts` — One active shopping cart per user (`ix_shopping_carts_one_active_per_user`)
- `cart_items` — Persistent cart line items with PostgreSQL-derived `unit_price` (`uq_cart_items_cart_product`)
- `orders` — Confirmed/cancelled orders with `order_number`, `subtotal`, `discount`, `payment_method`, `payment_status`, and `idempotency_key`
- `order_items` — Historical order line snapshots (`product_name_snapshot`, `unit_price`, `line_total`)

## Local Setup (PostgreSQL 17 Installed at `C:\Users\aksha\postgresql\17`)

1. Start/stop the local PostgreSQL server (if not already running):
   ```powershell
   pg_ctl -D "C:\Users\aksha\postgresql\data" -l "C:\Users\aksha\postgresql\postgres.log" start
   pg_ctl -D "C:\Users\aksha\postgresql\data" stop
   ```
2. Create the database (already initialized for `voicemart_ai`):
   ```sql
   CREATE DATABASE voicemart_ai;
   ```
3. Ensure `DATABASE_URL` is set in `backend/.env`.
4. Apply migrations from `VoiceMart-AI/backend`:
   ```powershell
   .\.venv\Scripts\alembic.exe upgrade head
   ```
