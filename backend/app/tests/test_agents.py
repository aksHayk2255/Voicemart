"""Automated tests for Phase 8 LangGraph multi-agent orchestration and fallback behavior."""

import json
import uuid
from decimal import Decimal
from types import SimpleNamespace
from typing import Any, List

import pytest
from fastapi.testclient import TestClient
from google.genai import errors as genai_errors
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

import app.models  # noqa: F401
from app.agents.graph import build_shopping_graph, run_shopping_graph
from app.agents.nodes.budget_agent import run_budget_agent
from app.agents.nodes.comparison_agent import run_comparison_agent
from app.agents.nodes.intent_agent import run_intent_agent
from app.agents.nodes.product_search_agent import run_product_search_agent
from app.agents.nodes.recommendation_agent import run_recommendation_agent
from app.agents.nodes.requirement_agent import run_requirement_agent
from app.agents.state import AgentGraphState
from app.api.deps import get_gemini_service
from app.core.config import Settings, get_settings
from app.core.security import create_access_token, hash_password
from app.database.base import Base
from app.database.seed import seed_catalog
from app.database.session import get_db
from app.main import app
from app.models.user import User, UserPreference
from app.services.gemini_service import GeminiService


class _FakeModels:
    def __init__(self, script: List[Any]) -> None:
        self._script = list(script)
        self.calls: List[dict] = []

    def generate_content(self, *, model: str, contents: str, config: Any) -> Any:
        self.calls.append({"model": model, "contents": json.loads(contents)})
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
        gemini_api_key="test-gemini-key-for-agent-suite",
        gemini_model="gemini-2.5-flash",
        gemini_timeout_seconds=10.0,
        gemini_max_retries=0,
        assistant_max_history_messages=12,
        agent_max_iterations=10,
        agent_max_budget_retries=1,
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
def api_client(db_session_factory, test_settings: Settings):
    def make_client(fake_client: Any = None):
        def override_get_db():
            db = db_session_factory()
            try:
                yield db
            finally:
                db.close()

        app.dependency_overrides[get_db] = override_get_db
        app.dependency_overrides[get_settings] = lambda: test_settings
        app.dependency_overrides[get_gemini_service] = lambda: GeminiService(
            settings=test_settings,
            client=fake_client,
            sleep_fn=lambda _: None,
        )
        return TestClient(app)

    yield make_client
    app.dependency_overrides.clear()


def test_graph_initialization_and_intent_classification(db_session_factory) -> None:
    """Tests 1 & 2: Compiled StateGraph initializes cleanly and IntentAgent classifies deterministically."""
    with db_session_factory() as db:
        compiled = build_shopping_graph(db=db, gemini_service=None)
        assert compiled is not None

    cases = [
        ("I need a chair, table and lamp under ₹10,000.", "shopping_request"),
        ("Search for laptops", "product_search"),
        ("Compare study chairs", "comparison_request"),
        ("Show cheaper alternatives.", "cheaper_alternatives"),
        ("Replace the chair.", "replace_item"),
        ("Remove the lamp.", "replace_item"),
        ("What is my remaining budget?", "budget_inquiry"),
        ("help", "general_help"),
    ]
    for msg, expected_intent in cases:
        res = run_intent_agent({"original_message": msg, "session_id": "s1"})
        assert res["intent"] == expected_intent
        assert res["intent_source"] == "deterministic"


def test_requirement_search_comparison_budget_recommendation_nodes(
    db_session_factory,
    test_settings: Settings,
) -> None:
    """Tests 3, 4, 5, 6, 7: Each specialized node functions independently against seeded DB."""
    nlu_json = json.dumps(
        {
            "intent": "shopping_request",
            "message": "Planning chair, table, and lamp under ₹10,000.",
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
    gemini = GeminiService(
        settings=test_settings,
        client=_FakeGenAIClient([nlu_json]),
        sleep_fn=lambda _: None,
    )

    state: AgentGraphState = {
        "user_id": "u1",
        "session_id": "s1",
        "original_message": "I need a chair, table and lamp under ₹10,000.",
        "intent": "shopping_request",
        "currency": "INR",
        "trace": [],
        "errors": [],
        "step_count": 0,
    }
    state.update(run_requirement_agent(state, gemini_service=gemini))
    assert state["budget"] == "10000"
    assert len(state["shopping_requirements"]["items"]) == 3

    with db_session_factory() as db:
        state.update(run_product_search_agent(state, db=db))

    assert len(state["selected_products"]) == 3
    selected_prices = {
        entry["slot_query"]: Decimal(entry["product"]["effective_price"])
        for entry in state["selected_products"]
    }
    assert selected_prices["chair"] == Decimal("3200.00")
    assert selected_prices["table"] == Decimal("4800.00")
    assert selected_prices["lamp"] == Decimal("1500.00")

    state.update(run_comparison_agent(state))
    assert len(state["comparison_results"]) == 3
    assert all(c["candidate_count"] >= 1 for c in state["comparison_results"])

    state.update(run_budget_agent(state))
    assert Decimal(state["budget_analysis"]["total_cost"]) == Decimal("9500.00")
    assert Decimal(state["budget_analysis"]["remaining_budget"]) == Decimal("500.00")
    assert state["budget_analysis"]["is_feasible"] is True

    # Tighten budget to ₹8,000 and verify RecommendationAgent produces lower-cost real DB swaps
    tight_state: AgentGraphState = {
        **state,
        "budget": "8000",
        "budget_revaluation_count": 0,
    }
    tight_state.update(run_budget_agent(tight_state))
    assert tight_state["budget_analysis"]["is_feasible"] is False
    assert Decimal(tight_state["budget_analysis"]["overrun_amount"]) == Decimal("1500.00")

    tight_state.update(run_recommendation_agent(tight_state))
    assert len(tight_state["recommendations"]) >= 1
    tight_state.update(run_budget_agent(tight_state))
    assert Decimal(tight_state["budget_analysis"]["total_cost"]) <= Decimal("8000.00")
    assert tight_state["budget_analysis"]["is_feasible"] is True


def test_clarification_routing_and_direct_search_shortcut(
    db_session_factory,
    test_settings: Settings,
) -> None:
    """Test 8 + Cost Control: Clarification skips search/budget nodes; simple search skips comparison."""
    clarify_json = json.dumps(
        {
            "intent": "clarification_needed",
            "message": "I need more details to furnish your bedroom.",
            "items": [],
            "requires_clarification": True,
            "clarification_question": "Which furniture items do you need and what is your budget?",
        }
    )
    with db_session_factory() as db:
        out = run_shopping_graph(
            {
                "user_id": "u1",
                "session_id": "s-clarify",
                "original_message": "I am furnishing my new bedroom.",
            },
            db=db,
            gemini_service=GeminiService(
                settings=test_settings,
                client=_FakeGenAIClient([clarify_json]),
                sleep_fn=lambda _: None,
            ),
            settings=test_settings,
        )
        assert out["clarification_required"] is True
        assert out["trace"] == ["intent_agent", "requirement_agent", "response_agent"]

        # Unbudgeted direct search skips comparison_agent, budget_agent, recommendation_agent
        direct_nlu = json.dumps(
            {
                "intent": "product_search",
                "message": "Searching for laptops.",
                "items": [{"query": "laptop", "category": "Electronics", "quantity": 1}],
            }
        )
        out_direct = run_shopping_graph(
            {
                "user_id": "u1",
                "session_id": "s-direct",
                "original_message": "Search for laptops",
            },
            db=db,
            gemini_service=GeminiService(
                settings=test_settings,
                client=_FakeGenAIClient([direct_nlu, "Found laptops in our Electronics catalog."]),
                sleep_fn=lambda _: None,
            ),
            settings=test_settings,
        )
        assert out_direct["trace"] == [
            "intent_agent",
            "requirement_agent",
            "product_search_agent",
            "response_agent",
        ]


def test_complete_multi_item_and_budget_overrun_end_to_end_workflows(
    db_session_factory,
    test_settings: Settings,
) -> None:
    """Tests 9 & 10: Complete ₹10,000 workflow + budget overrun loop against seeded DB."""
    nlu_10k = json.dumps(
        {
            "intent": "shopping_request",
            "message": "Planning chair, table and lamp under ₹10,000.",
            "budget": 10000,
            "currency": "INR",
            "items": [
                {"query": "chair", "category": "Furniture", "quantity": 1},
                {"query": "table", "category": "Furniture", "quantity": 1},
                {"query": "lamp", "category": "Lighting", "quantity": 1},
            ],
        }
    )

    def reply_10k(**kwargs) -> SimpleNamespace:
        payload = json.loads(kwargs["contents"])
        assert payload["estimated_matched_total_inr"] == "9500.00"
        assert payload["remaining_budget_inr"] == "500.00"
        return SimpleNamespace(
            text="Chair (₹3,200), Table (₹4,800), and Lamp (₹1,500) total ₹9,500 with ₹500 remaining."
        )

    with db_session_factory() as db:
        res_10k = run_shopping_graph(
            {
                "user_id": "u1",
                "session_id": "s-10k",
                "original_message": "I need a chair, table and lamp under ₹10,000.",
            },
            db=db,
            gemini_service=GeminiService(
                settings=test_settings,
                client=_FakeGenAIClient([nlu_10k, reply_10k]),
                sleep_fn=lambda _: None,
            ),
            settings=test_settings,
        )
        assert res_10k["response_source"] == "gemini"
        assert res_10k["trace"] == [
            "intent_agent",
            "requirement_agent",
            "product_search_agent",
            "comparison_agent",
            "budget_agent",
            "response_agent",
        ]
        assert res_10k["budget_analysis"]["is_feasible"] is True
        assert res_10k["budget_analysis"]["total_cost"] == "9500.00"

        # Now run an over-budget ₹8,000 request triggering RecommendationAgent -> BudgetAgent loop
        nlu_8k = json.dumps(
            {
                "intent": "shopping_request",
                "message": "Planning chair, table and lamp under ₹8,000.",
                "budget": 8000,
                "currency": "INR",
                "items": [
                    {"query": "chair", "category": "Furniture", "quantity": 1},
                    {"query": "table", "category": "Furniture", "quantity": 1},
                    {"query": "lamp", "category": "Lighting", "quantity": 1},
                ],
            }
        )
        res_8k = run_shopping_graph(
            {
                "user_id": "u1",
                "session_id": "s-8k",
                "original_message": "I need a chair, table and lamp under ₹8,000.",
            },
            db=db,
            gemini_service=GeminiService(
                settings=test_settings,
                client=_FakeGenAIClient([nlu_8k, "Recommended budget-friendly alternatives under ₹8,000."]),
                sleep_fn=lambda _: None,
            ),
            settings=test_settings,
        )
        assert "recommendation_agent" in res_8k["trace"]
        assert res_8k["trace"].count("budget_agent") == 2
        assert res_8k["budget_analysis"]["is_feasible"] is True
        assert Decimal(res_8k["budget_analysis"]["total_cost"]) <= Decimal("8000.00")
        assert len(res_8k["recommendations"]) >= 1


def test_follow_up_conversation_and_user_isolation_via_api(
    db_session_factory,
    test_settings: Settings,
    api_client,
) -> None:
    """Tests 11 & 12: Multi-turn follow-ups (replace, remove, budget, tighten) + user isolation."""
    with db_session_factory() as db:
        _, token_a = _create_user_and_token(
            db, email="multi_a@example.com", full_name="Alice", settings=test_settings
        )
        _, token_b = _create_user_and_token(
            db, email="multi_b@example.com", full_name="Bob", settings=test_settings
        )

    turn1_nlu = json.dumps(
        {
            "intent": "shopping_request",
            "message": "Searching chair, table, lamp under ₹10,000.",
            "budget": 10000,
            "items": [
                {"query": "chair", "category": "Furniture", "quantity": 1},
                {"query": "table", "category": "Furniture", "quantity": 1},
                {"query": "lamp", "category": "Lighting", "quantity": 1},
            ],
        }
    )
    turn2_replace_nlu = json.dumps(
        {
            "intent": "replace_item",
            "message": "Replacing chair with another option.",
            "items": [{"query": "chair", "category": "Furniture", "quantity": 1, "target_slot": "chair"}],
        }
    )
    turn4_budget_nlu = json.dumps(
        {
            "intent": "budget_inquiry",
            "message": "Checking remaining budget.",
            "items": [],
        }
    )
    turn5_tight_nlu = json.dumps(
        {
            "intent": "shopping_request",
            "message": "Checking all remaining items under ₹8,000.",
            "budget": 8000,
            "items": [],
        }
    )

    # Note: Turn 3 ("Remove the lamp.") runs deterministically inside RequirementAgent (0 NLU Gemini calls)
    # and calls ResponseAgent once!
    script = [
        turn1_nlu,
        "Selected Chair ₹3,200, Table ₹4,800, Lamp ₹1,500. Total ₹9,500.",
        turn2_replace_nlu,
        "Replaced chair with BasicSeat Compact Visitor Chair (₹2,199).",
        "Removed lamp. Remaining items total ₹6,999.",
        turn4_budget_nlu,
        "Your total is ₹6,999 with ₹3,001 remaining.",
        turn5_tight_nlu,
        "Everything fits under your ₹8,000 budget at ₹6,999.",
    ]
    client = api_client(fake_client=_FakeGenAIClient(script))

    r1 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_a}"},
        json={"message": "I need a chair, table and lamp under ₹10,000."},
    )
    assert r1.status_code == 200
    sid = r1.json()["session_id"]
    assert r1.json()["metadata"]["estimated_matched_total"] == "9500.00"
    assert "budget_agent" in r1.json()["metadata"]["agent_trace"]

    r2 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_a}"},
        json={"message": "Replace the chair.", "session_id": sid},
    )
    assert r2.status_code == 200
    assert any(p["name"] == "BasicSeat Compact Visitor Chair" for p in r2.json()["products"])

    r3 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_a}"},
        json={"message": "Remove the lamp.", "session_id": sid},
    )
    assert r3.status_code == 200
    assert len(r3.json()["requirements"]["items"]) == 2
    assert r3.json()["metadata"]["estimated_matched_total"] == "6999.00"

    r4 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_a}"},
        json={"message": "What is my remaining budget?", "session_id": sid},
    )
    assert r4.status_code == 200
    assert r4.json()["metadata"]["remaining_budget"] == "3001.00"

    r5 = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_a}"},
        json={"message": "Can I get all these products under ₹8,000?", "session_id": sid},
    )
    assert r5.status_code == 200
    assert r5.json()["metadata"]["budget_feasible"] is True
    assert r5.json()["metadata"]["remaining_budget"] == "1001.00"

    # Session isolation check
    r_cross = client.post(
        "/api/v1/assistant/chat",
        headers={"Authorization": f"Bearer {token_b}"},
        json={"message": "What is my remaining budget?", "session_id": sid},
    )
    assert r_cross.status_code == 404


def test_gemini_unavailable_database_unavailable_and_max_iterations_guard(
    db_session_factory,
    test_settings: Settings,
) -> None:
    """Tests 13, 14, 15: Deterministic Gemini fallback, DB failure safety, and max iteration cap."""
    # Test 13: Upstream Gemini 503 Unavailable -> deterministic fallback with real DB products
    unavailable_err = genai_errors.APIError(
        503, {"error": {"message": "Service temporarily unavailable"}}, None
    )
    with db_session_factory() as db:
        fallback_out = run_shopping_graph(
            {
                "user_id": "u1",
                "session_id": "s-fallback",
                "original_message": "I need a chair, table and lamp under ₹10,000.",
            },
            db=db,
            gemini_service=GeminiService(
                settings=test_settings,
                client=_FakeGenAIClient([unavailable_err]),
                sleep_fn=lambda _: None,
            ),
            settings=test_settings,
            allow_unavailable_fallback=True,
        )
        assert fallback_out["response_source"] == "deterministic_fallback"
        assert fallback_out["fallback_reason"] == "gemini_unavailable"
        assert fallback_out["budget_analysis"]["total_cost"] == "9500.00"
        assert "₹9500.00" in fallback_out["final_response"]

    # Test 14: Database unavailable (db=None) -> deterministic DB error notice, zero fake products
    nlu_ok = json.dumps(
        {
            "intent": "product_search",
            "message": "Searching for laptops.",
            "items": [{"query": "laptop", "category": "Electronics", "quantity": 1}],
        }
    )
    db_fail_out = run_shopping_graph(
        {
            "user_id": "u1",
            "session_id": "s-nodb",
            "original_message": "Search for laptops",
        },
        db=None,
        gemini_service=GeminiService(
            settings=test_settings,
            client=_FakeGenAIClient([nlu_ok]),
            sleep_fn=lambda _: None,
        ),
        settings=test_settings,
    )
    assert db_fail_out["response_source"] == "deterministic_fallback"
    assert db_fail_out["selected_products"] == []
    assert any(e["code"] == "database_unavailable" for e in db_fail_out["errors"])
    assert "could not reach the product catalog database" in db_fail_out["final_response"].lower()

    # Test 15: Strict max_iterations protection handles GraphRecursionError safely
    loop_out = run_shopping_graph(
        {
            "user_id": "u1",
            "session_id": "s-loop",
            "original_message": "I need a chair, table and lamp under ₹10,000.",
            "max_iterations": 2,
        },
        db=None,
        gemini_service=None,
        settings=test_settings,
    )
    assert loop_out["response_source"] == "deterministic_fallback"
    assert loop_out["fallback_reason"] == "max_iterations_exceeded"
