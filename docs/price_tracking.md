# VoiceMart AI — Price Observation History & Data Freshness (Phase 11)

## Separate Price History Storage
Historical observations are stored in `product_price_observations` (`ProductPriceObservation`), keeping immutable timestamps (`observed_at`), `price`, `previous_price`, `discount_price`, `stock_quantity`, `availability_status`, `source`, and `is_authorized_source` separated from canonical `products.price`.

## Authorized Price Updates
- Only trusted, authorized sources (`is_authorized_source=true`) update `products.price`, `products.discount_price`, and `products.stock_quantity`.
- Unauthorized imports record observations with `is_authorized_source=false` without altering live store pricing.
- Admin product creates, updates, and stock patches (`POST /products`, `PUT /products/{id}`, `PATCH /products/{id}/stock`) also log authorized price observations automatically.

## Freshness Thresholds (`PRICE_FRESHNESS_TTL_MINUTES`)
- Default TTL: `1440` minutes (24 hours), configurable via `PRICE_FRESHNESS_TTL_MINUTES`.
- Freshness evaluation (`compute_freshness`):
  - **`fresh`**: Latest authorized observation is within TTL (`is_live_claim_allowed=true`).
  - **`stale`**: Observation exceeds TTL or came from an unauthorized source (`is_live_claim_allowed=false`).
  - **`unverified`**: No observation timestamps exist yet (`is_live_claim_allowed=false`).
- VoiceMart never claims live market pricing when freshness is `stale` or `unverified`.

## API & Assistant Integration
- `GET /api/v1/products/{product_id}/price-history` returns current effective price, delta vs previous price, freshness metadata, and recent observations.
- LangGraph routes price-history and stock-check questions (`price_history_inquiry`, `availability_verification`) through `catalog_intelligence_agent` directly to PostgreSQL without calling extra planning agents.
