# VoiceMart AI — Intelligent Recommendation & Personalization Engine (Phase 10)

## Recommendation Workflow

```text
User Query (Voice or Text)
  │
  ├─► QueryUnderstandingAgent (use cases, budget, contextual "this product", personalization flags)
  ├─► RagRetrievalAgent (EmbeddingService + FaissVectorStore + KnowledgeDocs)
  ├─► ProductGroundingAgent (Re-queries PostgreSQL for live price, discount, stock & category)
  ├─► RecommendationAgent (Semantic score + stock + budget + user preference boost + alternatives)
  ├─► BudgetAgent (conditional Decimal verification)
  ├─► ExplanationAgent (Verified specs, missing specs notice, known limitations, source citations)
  └─► ResponseAgent (Gemini grounded explanation OR deterministic fallback formatter)
```

## Knowledge Base (`product_knowledge_documents`)

- Seeded idempotently via `python -m app.database.seed_knowledge` (8 verified entries across laptops, ergonomic seating, low-vision lighting, independent-living appliances, and catalog coverage notices).
- Every document tracks `title`, `content`, `category_id`, optional `product_id`, `source`, `source_type` (`verified_catalog`, `manufacturer_spec`, `accessibility_guide`, `curated_editorial`), `use_cases`, `advantages`, `limitations`, `version`, and `is_active`.
- Distinguishes clearly between:
  - **Verified database facts** (`PostgreSQL Catalog (<SKU>)`)
  - **Curated guides** (`accessibility_guide`, `manufacturer_spec`, `curated_editorial`)
  - **Missing specifications** (disclosed explicitly via `missing_specifications`)
  - **AI prose** (`explanation_source: "gemini"` vs `"deterministic_grounded"`)

## Personalization Engine (`user_recommendation_preferences`)

- Stores explicit non-sensitive preferences per `user_id`:
  - `preferred_categories`, `preferred_brands`, `typical_budget`, `min_price_preference`, `max_price_preference`, `explicit_preferences`, `personalization_enabled`.
- Separates read-only `contextual_signals` (`previously_viewed_categories`, `purchased_categories`, `frequently_purchased_product_ids`, `observed_average_order_total`) computed from the user's own non-cancelled orders rather than overwriting explicit settings.
- Exposed via:
  - `GET /api/v1/users/me/preferences/recommendations`
  - `PUT /api/v1/users/me/preferences/recommendations`
  - `DELETE /api/v1/users/me/preferences/recommendations`

## Recommendation & Similarity Endpoints (JWT Required)

- `GET /api/v1/recommendations` — Personalized catalog picks grounded in PostgreSQL + FAISS.
- `POST /api/v1/recommendations/search` — Semantic recommendation search with budget, category, brand, stock, and personalization flags.
- `GET /api/v1/recommendations/{product_id}/explanation` — Full grounded explanation, missing spec audit, limitations, provenance citations, and alternatives.
- `GET /api/v1/products/{product_id}/similar` — Vector-similar catalog products excluding source product.
- Admin Knowledge Endpoints (`require_admin`): `POST/PUT/DELETE /api/v1/knowledge`, `POST /api/v1/knowledge/rebuild-index`.

## Evaluation & Known Limitations

- **Retrieval verification:** Automated backend tests confirm semantic relevance (`Suggest a laptop for programming`, `comfortable chair for long working hours`), budget enforcement, honest missing-category notices (`Recommend a phone with a good camera and battery`), live DB price reflection, missing spec disclosure, user preference isolation, and prompt-injection redaction.
- **Gemini live status:** Currently verified with mocked `google-genai` responses and deterministic RAG fallbacks because `GEMINI_API_KEY` in `backend/.env` is not yet populated with a live key.
- **Semantic embedding scope:** Default CPU `LocalSemanticEmbeddingProvider` handles keyword/concept/trigram semantics deterministically without GPU or external download, though cloud dense embeddings (`EMBEDDING_PROVIDER=google_genai`) offer deeper open-domain phrasing once a live API key is supplied.
