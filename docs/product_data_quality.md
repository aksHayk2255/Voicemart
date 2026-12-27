# VoiceMart AI — Product Normalization, Enrichment & Data Quality (Phase 11)

## Normalization Rules (`normalization.py`)
- **Brands**: Aliases (e.g., `asus`, `lg electronics`, `philips`) normalize cleanly into canonical `brands` records.
- **Categories**: Variations (e.g., `laptops & electronics`, `lighting & lamps`) normalize onto VoiceMart's canonical `categories`.
- **SKUs & Names**: SKUs normalize to uppercase alphanumeric tokens (`VM-...`), whitespace is collapsed, and untrusted markup/directives are stripped.
- **Currency & Units**: Symbols (`₹`, `Rs`, `INR`) normalize to ISO `INR`; storage/memory/dimension/weight strings normalize spacing (`16 GB`, `512 GB`, `12 W`).

## Conservative Specification Enrichment (`enrichment.py`)
- Explicit feed specifications are merged with deterministic pattern extraction against verified product descriptions and linked curated knowledge documents.
- **Missing Specifications**: Evaluated per category schema (`Electronics`, `Furniture`, `Lighting`, `Home Appliances`, `Accessories`). Unspecified attributes stay explicitly listed in `missing_specifications` — Gemini is never permitted to invent specs.
- **Data Quality Scoring**: Each product receives a normalized `completeness_score` (`0.0` to `1.0`) and metadata issue flags (`missing_brand`, `missing_spoken_summary`, `no_structured_specifications`, `missing_image`).

## Verified Review Analytics Integrity
- `ProductReviewSummary` rows (`product_review_summaries`) are populated strictly when authorized feeds supply `verified_reviews` / `review_data`.
- Unreviewed products return `has_verified_reviews=false` and `data_status="unavailable"` from `GET /api/v1/products/{product_id}/reviews`.

## Admin Reporting
- `GET /api/v1/admin/catalog/data-quality` returns catalog-wide completeness metrics and missing specification counts.
