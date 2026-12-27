# VoiceMart AI — Embedding & FAISS Indexing Guide (Phase 10)

## Configuration Reference

Environment variables (defined in `VoiceMart-AI/backend/.env` / `.env.example`):

| Variable | Default | Description |
| :--- | :--- | :--- |
| `EMBEDDING_PROVIDER` | `auto` | `auto` \| `local_semantic` \| `google_genai` \| `sentence_transformers` |
| `EMBEDDING_MODEL` | `local-semantic-v1` | Active local or SentenceTransformer model identifier |
| `GEMINI_EMBEDDING_MODEL` | `gemini-embedding-001` | Google GenAI SDK embedding model when `EMBEDDING_PROVIDER=google_genai` |
| `EMBEDDING_DIMENSION` | `384` | Vector dimensionality (`64`–`3072`) |
| `FAISS_INDEX_DIR` | `data/faiss_index` | Persistent non-temp directory anchored to `backend/` |
| `RAG_CHUNK_SIZE` | `420` | Max characters per chunk |
| `RAG_CHUNK_OVERLAP` | `60` | Overlapping characters across adjacent chunks |
| `RAG_TOP_K` | `8` | Maximum grounded retrieval matches returned by default |
| `RAG_SIMILARITY_THRESHOLD` | `0.12` | Minimum inner-product cosine similarity cutoff |
| `RAG_INDEX_VERSION` | `v1` | Version tag validated on index load to prevent stale incompatibilities |

## Embedding Providers

1. **`LocalSemanticEmbeddingProvider` (`local-semantic-v1`, dim `384`)**:
   - Deterministic CPU-only numpy embedder combining token stems, adjacent bigrams, curated domain-concept synonym expansion (`programming` -> `coding`, `developer`, `ram`, `ssd`; `comfortable` -> `ergonomic`, `lumbar`; `battery` -> `mah`, `charging`), and character trigrams into unit L2-normalized `float32` vectors.
   - Zero network requirement and supports incremental document additions without basis drift.
2. **`GoogleGenAIEmbeddingProvider` (`gemini-embedding-001`, configurable dim)**:
   - Calls `client.models.embed_content` via the official `google-genai` SDK using `output_dimensionality=EMBEDDING_DIMENSION` with batch chunking and graceful local fallback on error.
3. **`SentenceTransformerEmbeddingProvider`**:
   - Optional adapter for local HuggingFace `SentenceTransformer` models when `sentence-transformers` is installed in the environment.

## Index Persistence & Lifecycle

- Persisted files under `VoiceMart-AI/backend/data/faiss_index/`:
  - `index.faiss` — Binary `faiss.IndexFlatIP` inner-product index over unit-normalized vectors (cosine similarity).
  - `metadata.json` — Index header (`index_version`, `model_name`, `dimension`), per-document SHA-256 `doc_hashes`, deleted chunk tombstones, and serialized `RagChunk` records.
- **Version & Dimension Validation:** On startup/load, `FaissVectorStore.load()` checks `index_version`, `model_name`, `dimension`, and `ntotal == len(chunks)`. Any mismatch automatically triggers clean reconstruction from PostgreSQL.
- **Rebuilding & Knowledge Seeding Commands:**
  ```powershell
  cd VoiceMart-AI\backend
  .\.venv\Scripts\alembic.exe upgrade head
  .\.venv\Scripts\python.exe -m app.database.seed
  .\.venv\Scripts\python.exe -m app.database.seed_knowledge
  .\.venv\Scripts\python.exe -c "from app.database.session import SessionLocal; from app.rag import RagIndexManager; db=SessionLocal(); print(RagIndexManager().rebuild_index(db)); db.close()"
  ```
- **Admin HTTP Rebuild:** `POST /api/v1/knowledge/rebuild-index` (with optional `?background=true` via FastAPI `BackgroundTasks`).
