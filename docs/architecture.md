# VoiceMart AI System Architecture (Phases 1–10)

## Overview

VoiceMart AI separates voice-first mobile accessibility from multi-agent RAG orchestration and persistent PostgreSQL commerce state:

1. **Mobile Client (`mobile/`):**
   - Built in Flutter with Material Design 3 light/dark/high-contrast themes and TalkBack semantics.
   - `AppState` manages operating mode (`BlindAccessibilityMode` vs `RegularShoppingMode`), JWT auth via `flutter_secure_storage`, persistent cart/checkout/orders, personalized RAG recommendations, and spoken recommendation navigation (`Repeat`, `Next`, `Previous`, `Explain`, `Compare`, `Add Recommended`).
   - `VoiceService` wraps `flutter_tts`, `speech_to_text`, and `SemanticsService.sendAnnouncement`.
   - `ApiClient` connects to FastAPI over `/api/v1`.

2. **Backend Service (`backend/`):**
   - FastAPI entrypoint (`app/main.py`) with CORS, structured JSON logging, centralized error handling, and `/api/v1/health`.
   - **RAG & FAISS (`backend/app/rag/`):** Loads normalized PostgreSQL catalog & verified `ProductKnowledgeDocument` entries, chunks text with prompt-injection sanitization, embeds via configurable providers (`LocalSemanticEmbeddingProvider` dim 384, optional `GoogleGenAIEmbeddingProvider` or `SentenceTransformerEmbeddingProvider`), persists `faiss.IndexFlatIP` + metadata under `backend/data/faiss_index/`, and always reconciles final prices/stock from PostgreSQL.
   - **LangGraph Orchestrator (`backend/app/agents/`):** Bounded `StateGraph` across `IntentAgent`, `RequirementAgent`, `QueryUnderstandingAgent`, `RagRetrievalAgent`, `ProductGroundingAgent`, `ComparisonAgent`, `BudgetAgent`, `RecommendationAgent`, `ExplanationAgent`, `CartOrderAgent`, and `ResponseAgent`.
   - **Persistent Commerce & Catalog Intelligence (`backend/app/services/`, `backend/app/integrations/catalog/`):** PostgreSQL 17 + SQLAlchemy 2.0 + Alembic migrations (`0001` through `0007_catalog_intelligence`) covering users, preferences, categories, brands, products, variants, sessions/messages, carts, orders, knowledge documents, recommendation preferences, import jobs, external mappings, price observations, review analytics, and admin audit logs.
