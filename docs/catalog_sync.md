# VoiceMart AI — Catalog & Incremental FAISS Synchronization (Phase 11)

## Incremental Vector Synchronization
Rather than re-embedding the full catalog on every mutation, `RagIndexManager.ensure_index_ready(db)` (`backend/app/rag/index_manager.py`) compares SHA-256 `doc_hashes` stored in `metadata.json` against current PostgreSQL `products` and active `product_knowledge_documents`:
1. Unchanged products keep their existing FAISS vectors and hashes.
2. Modified products remove old chunks (`remove_document`), re-chunk and embed only updated content, and append vectors.
3. Deactivated products (`is_active=false`) have obsolete chunks marked deleted and compacted cleanly.

## Synchronization Triggers
- Automatically triggered incrementally after:
  - CSV/JSON admin catalog imports (`POST /api/v1/admin/catalog/imports/*`)
  - Registered source syncs (`POST /api/v1/admin/catalog/sync/{provider_key}`)
  - Live PostgreSQL product mutations (`POST/PUT/PATCH/DELETE /api/v1/products/*`)
- Manual admin endpoint: `POST /api/v1/admin/catalog/sync-rag`.

## Index Health Inspection
`GET /api/v1/admin/catalog/sync-status` reports:
- Registered integration providers and persisted `ExternalCatalogSource` timestamps (`last_synced_at`).
- `rag_health`: `faiss_available`, `embedding_model`, `indexed_chunks`, `indexed_documents`, `authoritative_documents`, `pending_updates`, `obsolete_documents`, and `in_sync`.
