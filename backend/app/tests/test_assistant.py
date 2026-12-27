"""Automated tests for Phase 7 Gemini AI NLU, conversation persistence, and DB grounding."""

import json
import uuid
from types import SimpleNamespace
from typing import Any, List

import pytest
from fastapi.testclient import TestClient
from google.genai import errors as genai_errors
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

import app.models  # noqa: F401
from app.api.deps import get_gemini_service
from app.core.config import Settings, get_settings
from app.core.security import create_access_token, hash_password
from app.database.base import Base
from app.database.seed import seed_catalog
from app.database.session import get_db
from app.main import app
from app.models.product import Product
from app.models.shopping import ConversationMessage, ShoppingSession
from app.models.user import User, UserPreference
from app.services.gemini_service import GeminiService


class _FakeModels:
    def __init__(self, script: List[Any]) -> None:
        self._script = list(script)
        self.calls: List[dict] = []

    def generate_content(self, *, model: str, contents: str, config: Any) -> Any:
        self.calls.append(
            {
                "model": model,
                "contents": json.loads(contents),
                "config": config,
            }
        )
        if not self._script:
            raise RuntimeError("No scripted Gemini response left")
        next_item = self._script.pop(0)
        if isinstance(next_item, Exception):
            raise next_item
        if callable(next_item):
            return next_item(model=model, contents=contents, config=config)
        return SimpleNamespace(text=next_item)


class _FakeGenAIClient:
    def __init__(self, script: List[Any]) -> None:
        self.models = _FakeModels(script)


def _create_user_and_token(
    db: Session,
    *,
    email: str,
    full_name: str,
    settings: Settings,
) -> tuple[User, str]:
    user = User(
        email=email,
        hashed_password=hash_password("StrongPass123!"),
        full_name=full_name,
        role="customer",
        is_active=True,
    )
    user.preference = UserPreference(
        operating_mode="blind_accessibility",
        preferred_language="en-IN",
        speech_rate=0.5,
        voice_feedback_enabled=True,
        auto_speak_screens=True,
        high_contrast_enabled=True,
        theme_mode="system",
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    token = create_access_token(subject=str(user.id), settings=settings)
    return user, token


@pytest.fixture()
def test_settings() -> Settings:
    return Settings(
        environment="test",
        database_url="sqlite:///:memory:",
        jwt_secret_key="test-only-signing-secret-with-sufficient-entropy-0123456789",
        jwt_algorithm="HS256",
        access_token_expire_minutes=30,
        gemini_api_key="test-gemini-key-for-unit-suite",
        gemini_model="gemini-2.5-flash",
        gemini_timeout_seconds=10.0,
        gemini_max_retries=1,
        assistant_max_history_messages=6,
    )


@pytest.fixture()
def db_session_factory():
    engine = create_engine(
        "sqlite:///:memory:",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    TestingSessionLocal = sessionmaker(
        bind=engine,
        autocommit=False,
        autoflush=False,
        expire_on_commit=False,
    )
    Base.metadata.create_all(bind=engine)
    with TestingSessionLocal() as db:
        seed_catalog(db)

    yield TestingSessionLocal
    Base.metadata.drop_all(bind=engine)


@pytest.fixture()
def client_with_fake_gemini(db_session_factory, test_settings: Settings):
    def make_client(fake_client: Any = None, custom_settings: Settings | None = None):
        cfg = custom_settings or test_settings

        def override_get_db():
            db = db_session_factory()
            try:
                yield db
            finally:
                db.close()

        app.dependency_overrides[get_db] = override_get_db
        app.dependency_overrides[get_settings] = lambda: cfg
        if fake_client is not None:
            app.dependency_overrides[get_gemini_service] = lambda: GeminiService(
                settings=cfg,
                client=fake_client,
                sleep_fn=lambda _: None,
            )
        else:
            app.dependency_overrides[get_gemini_service] = lambda: GeminiService(
                settings=cfg,
                sleep_fn=lambda _: None,
            )
        return TestClient(app)

    yield make_client
    app.dependency_overrides.clear()


def test_gemini_configuration_loading_and_missing_key_handling(
    db_session_factory,
    client_with_fake_gemini,
) -> None:
    """Tests 1 & 2: Settings validation detects placeholder/missing keys cleanly."""
    missing_settings = Settings(
        environment="test",
        database_url="sqlite:///:memory:",
        jwt_secret_key="test-only-signing-secret-with-sufficient-entropy-0123456789",
        gemini_api_key="REPLACE_WITH_YOUR_GEMINI_API_KEY",
        gemini_model="gemini-2.5-flash",
    )
    assert missing_settings.is_gemini_configured is False

    configured_settings = Settings(
        environment="test",
        database_url="sqlite:///:memory:",
        jwt_secret_key="test-only-signing-secret-with-sufficient-entropy-0123456789",
        gemini_api_key="real-looking-env-key",
        gemini_model="gemini-2.5-pro",
    )
    assert configured_settings.is_gemini_configured is True
    assert configured_settings.gemini_model == "gemini-2.5-pro"

    with db_session_factory() as db:
        _, token = _create_user_and_token(
            db,
            email="nokey@example.com",
            full_name="NoKey User",
            settings=missing_settings,
        )

    client = client_with_fake_gemini(fake_client=None, custom_settings=missing_settings)
    res = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token}"},
        json={"message": "Find laptops under 50000"},
    )
    assert res.status_code == 503
    body = res.json()
    assert body["error"]["code"] == "gemini_not_configured"
    assert "GEMINI_API_KEY" in body["error"]["message"]


def test_successful_structured_shopping_plan_and_db_grounding(
    db_session_factory,
    test_settings: Settings,
    client_with_fake_gemini,
) -> None:
    """Tests 3, 11, 12: Multi-item NLU extracts items, queries PostgreSQL, never invents IDs/prices."""
    with db_session_factory() as db:
        _, token = _create_user_and_token(
            db,
            email="planner@example.com",
            full_name="Planner User",
            settings=test_settings,
        )

    nlu_json = json.dumps(
        {
            "intent": "shopping_request",
            "message": "Searching for chair, table, and lamp under ₹10,000.",
            "budget": 10000,
            "currency": "INR",
            "items": [
                {"query": "chair", "category": "Furniture", "quantity": 1},
                {"query": "table", "category": "Furniture", "quantity": 1},
                {"query": "lamp", "category": "Lighting", "quantity": 1},
            ],
            "requires_clarification": False,
        }
    )

    def grounded_reply(**kwargs) -> SimpleNamespace:
        payload = json.loads(kwargs["contents"])
        db_products = payload["database_products"]
        names = ", ".join(p["name"] for p in db_products[:3])
        return SimpleNamespace(
            text=f"From our catalog, I found: {names}. Estimated matched total is ₹{payload['estimated_matched_total_inr']}."
        )

    fake_client = _FakeGenAIClient([nlu_json, grounded_reply])
    client = client_with_fake_gemini(fake_client=fake_client)

    res = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "message": "I need a chair, table and lamp under ₹10,000.",
            "language": "en-IN",
        },
    )
    assert res.status_code == 200
    data = res.json()
    assert data["intent"] == "shopping_request"
    assert data["session_id"]
    assert data["metadata"]["source"] == "gemini"
    assert data["metadata"]["grounded_product_count"] >= 3
    assert len(data["products"]) >= 3

    # Every returned product must match an actual DB record
    with db_session_factory() as db:
        db_ids = {str(pid) for pid in db.scalars(select(Product.id)).all()}
        for prod in data["products"]:
            assert prod["id"] in db_ids


def test_invalid_model_output_and_malformed_json_rejection(
    db_session_factory,
    test_settings: Settings,
    client_with_fake_gemini,
) -> None:
    """Tests 4 & 5: Malformed JSON and invalid schema values return 502 gemini_invalid_output."""
    with db_session_factory() as db:
        _, token = _create_user_and_token(
            db,
            email="badjson@example.com",
            full_name="Bad Json",
            settings=test_settings,
        )

    # Case A: Malformed JSON
    client = client_with_fake_gemini(fake_client=_FakeGenAIClient(["{not valid json"]))
    res = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token}"},
        json={"message": "Find a study lamp"},
    )
    assert res.status_code == 502
    assert res.json()["error"]["code"] == "gemini_invalid_output"

    # Case B: Valid JSON syntax but negative budget violates Pydantic validation
    invalid_schema_json = json.dumps(
        {
            "intent": "product_search",
            "message": "Searching",
            "budget": -500,
            "currency": "INR",
            "items": [{"query": "lamp", "quantity": 0}],
        }
    )
    client = client_with_fake_gemini(
        fake_client=_FakeGenAIClient([invalid_schema_json])
    )
    res2 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token}"},
        json={"message": "Find a study lamp"},
    )
    assert res2.status_code == 502
    assert res2.json()["error"]["code"] == "gemini_invalid_output"


def test_gemini_timeout_retry_and_rate_limit_handling(
    db_session_factory,
    test_settings: Settings,
    client_with_fake_gemini,
) -> None:
    """Tests 6 & 7: Retries transient errors, returns 504 on timeout and 429 on rate limits."""
    with db_session_factory() as db:
        _, token = _create_user_and_token(
            db,
            email="retry@example.com",
            full_name="Retry User",
            settings=test_settings,
        )

    # Exhausts max_retries=1 on TimeoutError -> 504
    timeout_client = _FakeGenAIClient(
        [TimeoutError("read timed out"), TimeoutError("read timed out")]
    )
    client = client_with_fake_gemini(fake_client=timeout_client)
    res = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token}"},
        json={"message": "Find chairs"},
    )
    assert res.status_code == 504
    assert res.json()["error"]["code"] == "gemini_timeout"
    assert len(timeout_client.models.calls) == 2

    # Exhausts max_retries=1 on 429 APIError -> 429
    rate_err = genai_errors.APIError(
        429,
        {"error": {"message": "Quota exceeded"}},
        None,
    )
    rate_client = _FakeGenAIClient([rate_err, rate_err])
    client = client_with_fake_gemini(fake_client=rate_client)
    res2 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token}"},
        json={"message": "Find chairs"},
    )
    assert res2.status_code == 429
    assert res2.json()["error"]["code"] == "gemini_rate_limited"


def test_conversation_persistence_context_retention_and_user_isolation(
    db_session_factory,
    test_settings: Settings,
    client_with_fake_gemini,
) -> None:
    """Tests 8, 9, 10: Persists turns in DB, retains laptop+budget on 'Only show ASUS', isolates users."""
    with db_session_factory() as db:
        _, token_a = _create_user_and_token(
            db,
            email="alice@example.com",
            full_name="Alice",
            settings=test_settings,
        )
        _, token_b = _create_user_and_token(
            db,
            email="bob@example.com",
            full_name="Bob",
            settings=test_settings,
        )

    turn1_nlu = json.dumps(
        {
            "intent": "product_search",
            "message": "Searching laptops under ₹50,000.",
            "budget": 50000,
            "currency": "INR",
            "items": [{"query": "laptop", "category": "Electronics", "quantity": 1}],
        }
    )
    turn1_reply = "Found laptops under ₹50,000 from the catalog."

    # Follow-up NLU returns only brand filter — backend context merger retains laptop + ₹50,000!
    turn2_nlu = json.dumps(
        {
            "intent": "product_search",
            "message": "Filtering laptops to ASUS under ₹50,000.",
            "preferred_brand": "ASUS",
            "items": [],
        }
    )
    turn2_reply = "Filtered to ASUS laptops under ₹50,000."

    fake_client = _FakeGenAIClient([turn1_nlu, turn1_reply, turn2_nlu, turn2_reply])
    client = client_with_fake_gemini(fake_client=fake_client)

    res1 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_a}"},
        json={"message": "Find laptops under ₹50,000."},
    )
    assert res1.status_code == 200
    session_id = res1.json()["session_id"]

    res2 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_a}"},
        json={"message": "Only show ASUS.", "session_id": session_id},
    )
    assert res2.status_code == 200
    data2 = res2.json()
    assert data2["session_id"] == session_id
    assert data2["requirements"]["preferred_brand"] == "ASUS"
    assert str(data2["requirements"]["budget"]).startswith("50000")
    assert data2["requirements"]["items"][0]["query"] == "laptop"
    assert len(data2["products"]) >= 1
    assert all(p["brand"] == "ASUS" for p in data2["products"])

    # Verify persistence in DB tables
    with db_session_factory() as db:
        sess = db.get(ShoppingSession, uuid.UUID(session_id))
        assert sess is not None
        msgs = db.scalars(
            select(ConversationMessage).where(
                ConversationMessage.session_id == uuid.UUID(session_id)
            )
        ).all()
        assert len(msgs) == 4

    # Verify Alice sees her session and recent history
    hist_a = client.get(
        f"/api/v1/assistant/sessions/{session_id}",
        headers={"Authorization": f"Bearer {token_a}"},
    )
    assert hist_a.status_code == 200
    assert len(hist_a.json()["messages"]) == 4

    # User B cannot access or continue Alice's session
    cross_get = client.get(
        f"/api/v1/assistant/sessions/{session_id}",
        headers={"Authorization": f"Bearer {token_b}"},
    )
    assert cross_get.status_code == 404

    cross_chat = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_b}"},
        json={"message": "Show my items", "session_id": session_id},
    )
    assert cross_chat.status_code == 404


def test_no_fabricated_products_when_db_has_zero_matches(
    db_session_factory,
    test_settings: Settings,
    client_with_fake_gemini,
) -> None:
    """Test 12: Unknown item query returns 0 database products without inventing entries."""
    with db_session_factory() as db:
        _, token = _create_user_and_token(
            db,
            email="nomatch@example.com",
            full_name="NoMatch User",
            settings=test_settings,
        )

    nlu_json = json.dumps(
        {
            "intent": "product_search",
            "message": "Searching for quantum hologram projectors.",
            "budget": 500,
            "currency": "INR",
            "items": [{"query": "quantum hologram projector", "quantity": 1}],
        }
    )

    def reply_fn(**kwargs) -> SimpleNamespace:
        payload = json.loads(kwargs["contents"])
        assert payload["database_products"] == []
        return SimpleNamespace(
            text="No matching database product was found for quantum hologram projector under ₹500."
        )

    client = client_with_fake_gemini(
        fake_client=_FakeGenAIClient([nlu_json, reply_fn])
    )
    res = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token}"},
        json={"message": "Find quantum hologram projectors under 500"},
    )
    assert res.status_code == 200
    body = res.json()
    assert body["products"] == []
    assert body["metadata"]["grounded_product_count"] == 0
    assert "no matching" in body["message"].lower()
