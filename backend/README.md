# VoiceMart AI — Backend Service (FastAPI)

Modular Python FastAPI foundation with SQLAlchemy 2.0, PostgreSQL configuration, Alembic migrations, structured JSON logging, and centralized exception handling.

## Package Layout

- `app/api/` — Versioned API routers (`/api/v1`)
- `app/agents/` — LangGraph agent orchestration (Phase 2+)
- `app/ai/` — Gemini, LangChain, FAISS, Sentence Transformers (Phase 2+)
- `app/services/` — Business logic services
- `app/database/` — SQLAlchemy base, engine, and session management
- `app/models/` — PostgreSQL ORM models (`User`, `UserPreference`, `Category`, `Product`, `ShoppingSession`, `Order`, `OrderItem`)
- `app/schemas/` — Pydantic request/response schemas
- `app/core/` — Settings, structured logging, exceptions, security helpers
- `app/tests/` — Automated pytest suite

## Commands

```bash
pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
pytest
alembic upgrade head
```
