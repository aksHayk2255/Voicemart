# VoiceMart AI — RAG Architecture (Phase 10)

## Overview

VoiceMart AI implements a modular **Retrieval-Augmented Generation (RAG)** layer under `backend/app/rag/` to answer natural-language shopping, comfort, comparison, and explanation queries without fabricating product attributes, prices, ratings, or stock.

PostgreSQL 17 remains the **single source of truth** for pricing, discounts, availability, and specifications. FAISS stores normalized semantic chunk vectors referencing `product_id` and `knowledge_doc_id` metadata; every match is re-verified against PostgreSQL at query time.

## Module Breakdown (`backend/app/rag/`)

1. **`document_loader.py`**:
   - Loads active `Product` rows (`name`, `brand`, `category`, `price`, `discount_price`, `stock_quantity`, `description`, `attributes.specifications`, `attributes.features`) and active `ProductKnowledgeDocument` rows (`title`, `content`, `use_cases`, `advantages`, `limitations`, `source`, `source_type`, `version`).
   - Runs `sanitize_untrusted_text()` to remove control bytes and redact indirect prompt-injection directives (`ignore previous instructions`, `system:`, `execute checkout`, etc.).
2. **`document_chunker.py`**:
   - Splits long documents on sentence/whitespace boundaries (`RAG_CHUNK_SIZE=420`, `RAG_CHUNK_OVERLAP=60`) into `RagChunk` records keyed cleanly by `<doc_id>::v<version>::c<index>` with SHA-256 content hashes.
3. **`embedding_service.py`**:
   - Provides the `EmbeddingProvider` interface (`LocalSemanticEmbeddingProvider`, `GoogleGenAIEmbeddingProvider`, `SentenceTransformerEmbeddingProvider`) and LRU query caching inside `EmbeddingService`.
4. **`vector_store.py`**:
   - `FaissVectorStore` manages `faiss.IndexFlatIP` inner-product search over L2-normalized float32 vectors, atomic JSON metadata persistence (`index.faiss` + `metadata.json`), duplicate prevention, tombstone deletion + index compaction, similarity cutoff (`RAG_SIMILARITY_THRESHOLD`), and category/product metadata filtering.
5. **`index_manager.py`**:
   - `RagIndexManager` compares `doc_hashes` on PostgreSQL records against persisted index hashes to run incremental updates (`added`/`removed` only when changed) or full rebuilds (`rebuild_index`), avoiding unnecessary embedding regeneration on every API call.
6. **`retrieval_service.py`**:
   - Queries FAISS semantic vectors, deduplicates hits per `product_id`, resolves **live PostgreSQL `Product` rows**, attaches matching `ProductKnowledgeDocument` citations, and falls back gracefully to SQL `ILIKE` retrieval (`postgres_fallback`) if FAISS is unavailable.
7. **`rag_service.py`**:
   - Combines `RetrievalService` with `inspect_specification_coverage()` to flag unavailable/missing catalog specs (`Display`, `Weight`, `Camera`, `Battery`, etc.) and grade evidence confidence (`high`, `medium`, `low`).

## Prompt-Injection & Grounding Safeguards

- Retrieved text is sanitized during chunking and wrapped inside `"untrusted_evidence_snippets"` JSON payloads in Gemini prompts with explicit instructions forbidding command execution or price/checkout overrides.
- Catalog prices, stock availability, and specifications come strictly from PostgreSQL, never from vector metadata or LLM memory.
- **Phase 11 Incremental Sync:** Admin catalog imports (`POST /api/v1/admin/catalog/imports/*`), registered source syncs, and product updates automatically call `RagIndexManager.ensure_index_ready()` incrementally, and `GET /api/v1/admin/catalog/sync-status` monitors out-of-sync and obsolete chunk counts.
