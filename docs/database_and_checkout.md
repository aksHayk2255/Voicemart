# VoiceMart AI — Database Architecture, Checkout Workflow & Testing (Phases 9–10)

> For Phase 10 RAG knowledge documents (`product_knowledge_documents`) and personalization preferences (`user_recommendation_preferences`, migration `0006_rag_and_personalization`), also see [rag_architecture.md](rag_architecture.md) and [recommendation_engine.md](recommendation_engine.md).

## 1. Persistent Cart & Order Database Schema (`0005_persistent_cart_and_orders`)

### `shopping_carts`
- `id` (UUID PK), `user_id` (UUID FK -> `users.id` ON DELETE CASCADE)
- `status` (`active` | `checked_out` | `abandoned`)
- Partial unique index `ix_shopping_carts_one_active_per_user` guarantees **at most one `active` cart per user**.
- `created_at`, `updated_at`

### `cart_items`
- `id` (UUID PK), `cart_id` (UUID FK -> `shopping_carts.id` ON DELETE CASCADE), `product_id` (UUID FK -> `products.id` ON DELETE RESTRICT)
- Unique constraint `uq_cart_items_cart_product (cart_id, product_id)`
- `quantity` (`ck_cart_items_quantity_pos`, `>= 1`), `unit_price` (`NUMERIC(12, 2)`, derived strictly from PostgreSQL `Product.effective_price`)
- `created_at`, `updated_at`

### `orders` & `order_items`
- `orders`: `id` (UUID PK), `user_id` (UUID FK -> `users.id`), `order_number` (unique `VM-XXXXXXXX`), `status` / `order_status` (`confirmed` | `processing` | `shipped` | `delivered` | `cancelled`), `subtotal`, `discount`, `total_amount`, `currency` (`INR`), `payment_method` (`cash_on_delivery` | `simulated_online_payment`), `payment_status` (`cod_pending` | `simulated_success` | `pending` | `failed`), `shipping_address` / `delivery_address`, `recipient_name`, `phone_number`, `idempotency_key` (unique per user `uq_orders_user_idempotency_key`), `notes`, `created_at`, `updated_at`.
- `order_items`: `id` (UUID PK), `order_id` (UUID FK -> `orders.id` ON DELETE CASCADE), `product_id` (UUID FK -> `products.id`), `product_name_snapshot`, `quantity`, `unit_price`, `line_total` / `subtotal`.
- Snapshotting `product_name_snapshot` and `unit_price` preserves historical order accuracy if the catalog later edits product names or prices.

---

## 2. Transactional Checkout & Cancellation Workflow

```text
POST /api/v1/orders/checkout (JWT + optional Idempotency-Key)
  │
  ├─► 1. Check (user_id, idempotency_key) -> Return existing OrderRead if duplicate retry
  ├─► 2. Load user's active ShoppingCart -> 400 empty_cart if empty
  ├─► 3. If payment_method == "simulated_online_payment" & simulate_payment_failure:
  │       └─► 402 simulated_payment_failed (cart items & stock untouched)
  ├─► 4. Lock catalog rows deterministically:
  │       SELECT ... FROM products WHERE id IN (...) ORDER BY id FOR UPDATE
  ├─► 5. Validate is_active & stock_quantity >= cart_item.quantity -> 409 insufficient_stock on shortfall
  ├─► 6. Compute authoritative PostgreSQL Decimal totals (subtotal, discount, total_amount)
  ├─► 7. Deduct stock_quantity, create Order + OrderItems snapshots, clear active CartItems
  └─► 8. COMMIT transaction -> 201 Created (OrderRead)
```

Cancellation (`POST /api/v1/orders/{order_id}/cancel`):
- Enforces `Order.user_id == current_user.id`.
- Rejects `shipped` / `delivered` orders (`400 order_cannot_cancel`); idempotent on `cancelled`.
- Locks ordered products (`FOR UPDATE`), restores `stock_quantity += item.quantity`, sets `status = "cancelled"`, and commits atomically.

> **Payment Safety Note:** VoiceMart AI supports **Cash on Delivery** (`cod_pending`) and **Simulated Online Payment** (`simulated_success` / `failed`) only. No real payment gateway is integrated, no real money is processed, and no card/bank credentials are stored.

---

## 3. Cart & Order API Endpoints (JWT Required)

| Method & Path | Description |
| :--- | :--- |
| `GET /api/v1/cart` | Get or auto-create user's single active cart with server totals |
| `GET /api/v1/cart/summary` | Lightweight authoritative totals (`item_count`, `subtotal`, `discount`, `total_amount`) |
| `POST /api/v1/cart/items` | Add product (`product_id`, `quantity`); ignores any client price fields |
| `PUT /api/v1/cart/items/{item_id}` | Update owned item quantity (`quantity >= 1`) with stock validation |
| `DELETE /api/v1/cart/items/{item_id}` | Remove owned item from active cart |
| `DELETE /api/v1/cart` | Clear all items from active cart |
| `POST /api/v1/orders/checkout` | Transactional checkout (`cash_on_delivery` or `simulated_online_payment`) |
| `GET /api/v1/orders` | List authenticated user's orders (newest first) |
| `GET /api/v1/orders/{order_id}` | Retrieve one user-owned order (`404` for other users) |
| `POST /api/v1/orders/{order_id}/cancel` | Cancel eligible user-owned order and restore PostgreSQL stock |

---

## 4. Testing Commands

```powershell
# Backend (unit, auth, products, Gemini NLU, LangGraph agents, persistent cart & orders)
cd VoiceMart-AI\backend
.\.venv\Scripts\alembic.exe upgrade head
.\.venv\Scripts\python.exe -m pytest -v

# Flutter (accessibility, auth, catalog, assistant, persistent cart & checkout/orders)
cd ..\mobile
flutter pub get
flutter analyze
flutter test
```
