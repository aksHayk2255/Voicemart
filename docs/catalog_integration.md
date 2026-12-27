# VoiceMart AI — External Catalog Integration Architecture (Phase 11)

## Overview
Phase 11 extends VoiceMart AI with an extensible, administrator-controlled catalog integration pipeline under `backend/app/integrations/catalog/`. PostgreSQL 17 remains the sole authoritative catalog and pricing database.

## Provider Architecture
- **`BaseCatalogProvider`** (`base_provider.py`): Contract normalizing CSV, JSON, manufacturer, and authorized API payloads into validated `ExternalProductRecord` and `ExternalVariantRecord` models.
- **`CatalogProviderRegistry`** (`provider_registry.py`): Registers:
  - `csv_import` (`CsvCatalogProvider`)
  - `json_import` (`JsonCatalogProvider`)
  - `manufacturer_feed` (`ManufacturerFeedProvider`)
  - `authorized_api` (`AuthorizedApiFeedProvider`)

## Duplicate Protection & Provenance
- Exact matching resolves first via `(provider_key, external_product_id)` in `product_external_mappings`, then via normalized canonical `products.sku`.
- Probable name duplicates within the same category and brand (`token similarity >= 0.72`) are recorded in `catalog_import_jobs.duplicate_candidates` for admin review via `GET /api/v1/admin/catalog/duplicates` and are **never auto-merged**.
- Every import stores `source_provenance` on `products.attributes` and `product_external_mappings`.

## Security Controls
- All import, source registration, brand, variant, and sync endpoints require `require_admin`.
- File uploads validate allowed extensions (`.csv`, `.json`) and byte limit (`CATALOG_IMPORT_MAX_BYTES`, default `2097152` bytes).
- Imported text passes through `sanitize_untrusted_text(...)` to redact indirect prompt-injection directives before PostgreSQL storage and FAISS indexing.
- External HTTP feed sync is disabled by default (`CATALOG_EXTERNAL_SYNC_ENABLED=false`) and never scrapes unauthorized websites.
- Privileged mutations are recorded in `admin_audit_logs`.
