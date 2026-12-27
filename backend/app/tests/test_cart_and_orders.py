"""Automated tests for Phase 9 persistent cart, checkout, orders, and LangGraph cart/order orchestration."""

import json
import uuid
from decimal import Decimal
from types import SimpleNamespace
from typing import Any, List

import pytest
from fastapi.testclient import TestClient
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
from app.models.shopping import CartItem, Order, ShoppingCart
from app.models.user import User, UserPreference
from app.services.gemini_service import GeminiService


class _FakeModels:
    def __init__(self, script: List[Any]) -> None:
        self._script = list(script)

    def generate_content(self, *, model: str, contents: str, config: Any) -> Any:
        if not self._script:
            return SimpleNamespace(text="No more scripted responses.")
        item = self._script.pop(0)
        if isinstance(item, Exception):
            raise item
        return SimpleNamespace(text=item)


class _FakeGenAIClient:
    def __init__(self, script: List[Any]) -> None:
        self.models = _FakeModels(script)


@pytest.fixture()
def test_settings() -> Settings:
    return Settings(
        environment="test",
        database_url="sqlite:///:memory:",
        jwt_secret_key="test-only-signing-secret-with-sufficient-entropy-0123456789",
        jwt_algorithm="HS256",
        access_token_expire_minutes=30,
        gemini_api_key="test-gemini-key-for-cart-order-tests",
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
    Base.metadata.create_all(bind=engine)
    SessionLocal = sessionmaker(
        autocommit=False,
        autoflush=False,
        expire_on_commit=False,
        bind=engine,
    )
    with SessionLocal() as db:
        seed_catalog(db)
    yield SessionLocal
    Base.metadata.drop_all(bind=engine)


@pytest.fixture()
def api_client_factory(db_session_factory, test_settings: Settings):
    def make_client(script: List[Any] | None = None) -> TestClient:
        def override_db():
            db = db_session_factory()
            try:
                yield db
            finally:
                db.close()

        app.dependency_overrides[get_db] = override_db
        app.dependency_overrides[get_settings] = lambda: test_settings
        app.dependency_overrides[get_gemini_service] = lambda: GeminiService(
            settings=test_settings,
            client=_FakeGenAIClient(script or []),
            sleep_fn=lambda _: None,
        )
        return TestClient(app)

    yield make_client
    app.dependency_overrides.clear()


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
        phone_number="+919876543210",
        role="customer",
        is_active=True,
    )
    user.preference = UserPreference(
        operating_mode="blind_accessibility",
        preferred_language="en-IN",
        speech_rate=0.5,
        voice_feedback_enabled=True,
        auto_speak_screens=True,
        high_contrast_enabled=False,
        theme_mode="system",
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    token = create_access_token(subject=str(user.id), settings=settings)
    return user, token


def test_cart_creation_add_update_remove_clear_and_discount_calculations(
    db_session_factory,
    api_client_factory,
    test_settings: Settings,
) -> None:
    """Tests cart auto-creation, server-side pricing, discount calculation, stock guards, update & delete."""
    with db_session_factory() as db:
        user, token = _create_user_and_token(
            db, email="cart-user@voicemart.test", full_name="Cart Tester", settings=test_settings
        )
        user_id = user.id
        # Create one discounted product and one standard product to verify exact decimal math
        chair = db.scalar(select(Product).where(Product.price == Decimal("3200.00")).limit(1))
        lamp = db.scalar(select(Product).where(Product.price == Decimal("1500.00")).limit(1))
        assert chair is not None and lamp is not None
        chair_id = str(chair.id)
        lamp_id = str(lamp.id)
        chair.discount_price = Decimal("2800.00")
        lamp.stock_quantity = 3
        db.commit()

    client = api_client_factory()
    headers = {"Authorization": f"Bearer {token}"}

    # 1. GET /cart auto-creates single active cart; repeated calls reuse same ID
    first_cart = client.get("/api/v1/cart", headers=headers)
    assert first_cart.status_code == 200
    cart_id = first_cart.json()["id"]
    second_cart = client.get("/api/v1/cart", headers=headers)
    assert second_cart.status_code == 200
    assert second_cart.json()["id"] == cart_id
    assert second_cart.json()["items"] == []

    # 2. Price manipulation attempt on POST /cart/items is ignored; DB price applies
    add_chair = client.post(
        "/api/v1/cart/items",
        headers=headers,
        json={"product_id": chair_id, "quantity": 1, "unit_price": "1.00", "total_amount": "1.00"},
    )
    assert add_chair.status_code == 200
    data = add_chair.json()
    assert len(data["items"]) == 1
    assert Decimal(str(data["items"][0]["unit_price"])) == Decimal("2800.00")
    assert Decimal(str(data["summary"]["subtotal"])) == Decimal("3200.00")
    assert Decimal(str(data["summary"]["discount"])) == Decimal("400.00")
    assert Decimal(str(data["summary"]["total_amount"])) == Decimal("2800.00")

    # 3. Add 2 lamps & verify combined subtotal / discount / total_amount
    add_lamp = client.post(
        "/api/v1/cart/items",
        headers=headers,
        json={"product_id": lamp_id, "quantity": 2},
    )
    assert add_lamp.status_code == 200
    summary = add_lamp.json()["summary"]
    # Chair regular 3200 (2800 effective) + 2*1500 = 6200 subtotal, 400 discount, 5800 total
    assert summary["item_count"] == 3
    assert summary["distinct_items"] == 2
    assert Decimal(str(summary["subtotal"])) == Decimal("6200.00")
    assert Decimal(str(summary["discount"])) == Decimal("400.00")
    assert Decimal(str(summary["total_amount"])) == Decimal("5800.00")

    lamp_item_id = next(
        item["id"] for item in add_lamp.json()["items"] if item["product_id"] == lamp_id
    )

    # 4. Update quantity beyond available stock (3) returns 400 insufficient_stock
    over_stock = client.put(
        f"/api/v1/cart/items/{lamp_item_id}",
        headers=headers,
        json={"quantity": 10},
    )
    assert over_stock.status_code == 400
    assert over_stock.json()["error"]["code"] == "insufficient_stock"

    # Valid update quantity to 1
    upd_ok = client.put(
        f"/api/v1/cart/items/{lamp_item_id}",
        headers=headers,
        json={"quantity": 1},
    )
    assert upd_ok.status_code == 200
    assert Decimal(str(upd_ok.json()["summary"]["total_amount"])) == Decimal("4300.00")

    # GET /cart/summary matches
    sum_resp = client.get("/api/v1/cart/summary", headers=headers)
    assert sum_resp.status_code == 200
    assert Decimal(str(sum_resp.json()["total_amount"])) == Decimal("4300.00")

    # 5. Remove single item and then clear remaining item
    del_one = client.delete(f"/api/v1/cart/items/{lamp_item_id}", headers=headers)
    assert del_one.status_code == 200
    assert del_one.json()["summary"]["item_count"] == 1

    cleared = client.delete("/api/v1/cart", headers=headers)
    assert cleared.status_code == 200
    assert cleared.json()["items"] == []
    assert cleared.json()["summary"]["item_count"] == 0

    with db_session_factory() as db:
        active_carts = db.scalars(
            select(ShoppingCart).where(ShoppingCart.user_id == user_id, ShoppingCart.status == "active")
        ).all()
        assert len(active_carts) == 1


def test_cod_checkout_snapshots_idempotency_stock_and_cancel(
    db_session_factory,
    api_client_factory,
    test_settings: Settings,
) -> None:
    """Tests empty cart checkout rejection, COD checkout, price manipulation guard, snapshots, idempotency & cancellation."""
    with db_session_factory() as db:
        _, token = _create_user_and_token(
            db, email="buyer@voicemart.test", full_name="Anita Buyer", settings=test_settings
        )
        chair = db.scalar(select(Product).where(Product.price == Decimal("3200.00")).limit(1))
        assert chair is not None
        chair_id = chair.id
        initial_stock = chair.stock_quantity
        chair_name = chair.name

    client = api_client_factory()
    headers = {"Authorization": f"Bearer {token}"}

    # 1. Empty cart checkout rejected
    empty_resp = client.post(
        "/api/v1/orders/checkout",
        headers=headers,
        json={
            "delivery_address": "12 MG Road, Bengaluru",
            "payment_method": "cash_on_delivery",
        },
    )
    assert empty_resp.status_code == 400
    assert empty_resp.json()["error"]["code"] == "empty_cart"

    # 2. Add 2 chairs to cart
    add_resp = client.post(
        "/api/v1/cart/items",
        headers=headers,
        json={"product_id": str(chair_id), "quantity": 2},
    )
    assert add_resp.status_code == 200

    # 3. Checkout with forged price fields & Idempotency-Key header
    idem_key = f"idem-{uuid.uuid4().hex}"
    checkout_resp = client.post(
        "/api/v1/orders/checkout",
        headers={**headers, "Idempotency-Key": idem_key},
        json={
            "delivery_address": "12 MG Road, Bengaluru 560001",
            "recipient_name": "Anita Buyer",
            "payment_method": "cash_on_delivery",
            "total_amount": "1.00",
            "subtotal": "1.00",
        },
    )
    assert checkout_resp.status_code == 201
    order = checkout_resp.json()
    assert order["order_number"].startswith("VM-")
    assert order["payment_method"] == "cash_on_delivery"
    assert order["payment_status"] == "cod_pending"
    assert order["order_status"] == "confirmed"
    assert Decimal(str(order["total_amount"])) == Decimal("6400.00")
    assert order["items"][0]["product_name_snapshot"] == chair_name
    assert Decimal(str(order["items"][0]["unit_price"])) == Decimal("3200.00")

    # 4. Duplicate checkout with same idempotency key returns identical order without double deducting stock
    dup_resp = client.post(
        "/api/v1/orders/checkout",
        headers=headers,
        json={
            "delivery_address": "12 MG Road, Bengaluru 560001",
            "payment_method": "cash_on_delivery",
            "idempotency_key": idem_key,
        },
    )
    assert dup_resp.status_code == 201
    assert dup_resp.json()["id"] == order["id"]
    assert dup_resp.json()["order_number"] == order["order_number"]

    # Cart cleared & stock decremented by 2 (only once)
    cart_after = client.get("/api/v1/cart", headers=headers)
    assert cart_after.status_code == 200
    assert cart_after.json()["items"] == []

    with db_session_factory() as db:
        reloaded = db.scalar(select(Product).where(Product.id == chair_id))
        assert reloaded is not None
        assert reloaded.stock_quantity == initial_stock - 2
        # Mutate catalog product price & name to verify historical order snapshot immutability
        reloaded.name = "Renamed Chair Model"
        reloaded.price = Decimal("9999.00")
        db.commit()

    # 5. Order history & details preserve historical name & price snapshot
    hist = client.get("/api/v1/orders", headers=headers)
    assert hist.status_code == 200
    assert len(hist.json()) == 1
    assert hist.json()[0]["items"][0]["product_name_snapshot"] == chair_name
    assert Decimal(str(hist.json()[0]["total_amount"])) == Decimal("6400.00")

    detail = client.get(f"/api/v1/orders/{order['id']}", headers=headers)
    assert detail.status_code == 200
    assert detail.json()["order_number"] == order["order_number"]

    # 6. Cancel order restores stock & sets status to cancelled
    cancel_resp = client.post(
        f"/api/v1/orders/{order['id']}/cancel",
        headers=headers,
        json={"reason": "Changed delivery timing"},
    )
    assert cancel_resp.status_code == 200
    assert cancel_resp.json()["order_status"] == "cancelled"

    with db_session_factory() as db:
        restored = db.scalar(select(Product).where(Product.id == chair_id))
        assert restored is not None
        assert restored.stock_quantity == initial_stock

    # Re-cancelling is idempotent and does NOT double-restore stock
    second_cancel = client.post(f"/api/v1/orders/{order['id']}/cancel", headers=headers)
    assert second_cancel.status_code == 200
    assert second_cancel.json()["order_status"] == "cancelled"
    with db_session_factory() as db:
        restored_again = db.scalar(select(Product).where(Product.id == chair_id))
        assert restored_again is not None
        assert restored_again.stock_quantity == initial_stock
        # Delivered orders cannot be cancelled
        stored_order = db.scalar(select(Order).where(Order.id == uuid.UUID(order["id"])))
        assert stored_order is not None
        stored_order.status = "delivered"
        db.commit()

    delivered_cancel = client.post(f"/api/v1/orders/{order['id']}/cancel", headers=headers)
    assert delivered_cancel.status_code == 400
    assert delivered_cancel.json()["error"]["code"] == "order_cannot_cancel"


def test_simulated_payment_checkout_failure_and_user_isolation(
    db_session_factory,
    api_client_factory,
    test_settings: Settings,
) -> None:
    """Tests simulated online payment success/failure, stock mismatch at checkout, and strict cross-user isolation."""
    with db_session_factory() as db:
        _, token_a = _create_user_and_token(
            db, email="user-a@voicemart.test", full_name="User A", settings=test_settings
        )
        _, token_b = _create_user_and_token(
            db, email="user-b@voicemart.test", full_name="User B", settings=test_settings
        )
        lamp = db.scalar(select(Product).where(Product.price == Decimal("1500.00")).limit(1))
        assert lamp is not None
        lamp_id = lamp.id
        lamp_stock = lamp.stock_quantity

    client = api_client_factory()
    headers_a = {"Authorization": f"Bearer {token_a}"}
    headers_b = {"Authorization": f"Bearer {token_b}"}

    # Unauthenticated access rejected
    assert client.get("/api/v1/cart").status_code == 401
    assert client.get("/api/v1/orders").status_code == 401

    # User A adds 2 lamps
    add_a = client.post(
        "/api/v1/cart/items",
        headers=headers_a,
        json={"product_id": str(lamp_id), "quantity": 2},
    )
    assert add_a.status_code == 200
    item_id_a = add_a.json()["items"][0]["id"]

    # User B cannot update or delete User A's cart item
    assert (
        client.put(f"/api/v1/cart/items/{item_id_a}", headers=headers_b, json={"quantity": 1}).status_code
        == 404
    )
    assert client.delete(f"/api/v1/cart/items/{item_id_a}", headers=headers_b).status_code == 404

    # Simulated payment failure preserves cart & stock
    fail_resp = client.post(
        "/api/v1/orders/checkout",
        headers=headers_a,
        json={
            "delivery_address": "44 Park Street, Kolkata",
            "payment_method": "simulated_online_payment",
            "simulate_payment_failure": True,
        },
    )
    assert fail_resp.status_code == 402
    assert fail_resp.json()["error"]["code"] == "simulated_payment_failed"
    assert client.get("/api/v1/cart", headers=headers_a).json()["summary"]["item_count"] == 2

    # Stock drop below cart quantity triggers 409 insufficient_stock on checkout
    with db_session_factory() as db:
        prod = db.scalar(select(Product).where(Product.id == lamp_id))
        assert prod is not None
        prod.stock_quantity = 1
        db.commit()

    stock_err = client.post(
        "/api/v1/orders/checkout",
        headers=headers_a,
        json={
            "delivery_address": "44 Park Street, Kolkata",
            "payment_method": "simulated_online_payment",
        },
    )
    assert stock_err.status_code == 409
    assert stock_err.json()["error"]["code"] == "insufficient_stock"

    # Restore sufficient stock and complete simulated online payment
    with db_session_factory() as db:
        prod = db.scalar(select(Product).where(Product.id == lamp_id))
        assert prod is not None
        prod.stock_quantity = lamp_stock
        db.commit()

    paid_resp = client.post(
        "/api/v1/orders/checkout",
        headers=headers_a,
        json={
            "delivery_address": "44 Park Street, Kolkata",
            "payment_method": "simulated_online_payment",
            "idempotency_key": "sim-pay-001",
        },
    )
    assert paid_resp.status_code == 201
    paid_order = paid_resp.json()
    assert paid_order["payment_method"] == "simulated_online_payment"
    assert paid_order["payment_status"] == "simulated_success"
    assert "Simulated online payment" in (paid_order.get("notes") or "")

    # User B cannot view or cancel User A's order
    assert client.get("/api/v1/orders", headers=headers_b).json() == []
    assert client.get(f"/api/v1/orders/{paid_order['id']}", headers=headers_b).status_code == 404
    assert (
        client.post(f"/api/v1/orders/{paid_order['id']}/cancel", headers=headers_b).status_code == 404
    )


def test_langgraph_voice_cart_checkout_and_order_commands(
    db_session_factory,
    api_client_factory,
    test_settings: Settings,
) -> None:
    """Tests Phase 9 LangGraph cart, contextual resolution, confirmation gate, checkout, history & cancel."""
    with db_session_factory() as db:
        user, token = _create_user_and_token(
            db, email="voice-cart@voicemart.test", full_name="Voice Shopper", settings=test_settings
        )
        user_id = user.id
        chair = db.scalar(select(Product).where(Product.price == Decimal("3200.00")).limit(1))
        assert chair is not None
        initial_chair_stock = chair.stock_quantity

    nlu_multi = json.dumps(
        {
            "intent": "shopping_request",
            "message": "Found chair and lamp in your budget.",
            "budget": 10000,
            "currency": "INR",
            "items": [
                {"query": "chair", "category": "Furniture", "quantity": 1},
                {"query": "lamp", "category": "Lighting", "quantity": 1},
            ],
            "requires_clarification": False,
        }
    )

    client = api_client_factory(script=[nlu_multi, "Here are a chair and lamp under your budget."])
    headers = {"Authorization": f"Bearer {token}"}

    # 1. Start shopping plan to establish conversational product context ('chair', 'lamp')
    plan_resp = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"message": "I need a chair and lamp under ₹10,000."},
    )
    assert plan_resp.status_code == 200
    session_id = plan_resp.json()["session_id"]

    # 2. Contextual add_to_cart: "Add this chair to my cart."
    add_chair_resp = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "Add this chair to my cart."},
    )
    assert add_chair_resp.status_code == 200
    add_chair_body = add_chair_resp.json()
    assert add_chair_body["intent"] == "add_to_cart"
    assert add_chair_body["metadata"]["cart_summary"]["item_count"] == 1
    assert Decimal(str(add_chair_body["metadata"]["cart_summary"]["total_amount"])) == Decimal("3200.00")

    # 3. Quantity extraction add_to_cart: "Add two lamps."
    add_lamps_resp = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "Add two lamps."},
    )
    assert add_lamps_resp.status_code == 200
    assert add_lamps_resp.json()["intent"] == "add_to_cart"
    assert add_lamps_resp.json()["metadata"]["cart_summary"]["item_count"] == 3
    assert Decimal(str(add_lamps_resp.json()["metadata"]["cart_summary"]["total_amount"])) == Decimal("6200.00")

    # 4. View cart & cart total
    view_resp = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "Show my cart."},
    )
    assert view_resp.status_code == 200
    assert view_resp.json()["intent"] == "view_cart"
    assert view_resp.json()["metadata"]["suggested_route"] == "/cart"

    pay_resp = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "How much do I need to pay?"},
    )
    assert pay_resp.status_code == 200
    assert pay_resp.json()["intent"] == "cart_total"
    assert "6,200" in pay_resp.json()["message"]

    # 5. Remove contextual item: "Remove the lamp." (active cart context routes cleanly)
    remove_resp = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "Remove the lamp."},
    )
    assert remove_resp.status_code == 200
    assert remove_resp.json()["intent"] == "remove_from_cart"
    assert remove_resp.json()["metadata"]["cart_summary"]["item_count"] == 1
    assert Decimal(str(remove_resp.json()["metadata"]["cart_summary"]["total_amount"])) == Decimal("3200.00")

    # 6. Checkout safety: must require explicit confirmation first!
    ask_checkout = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "Place my order using cash on delivery."},
    )
    assert ask_checkout.status_code == 200
    ask_body = ask_checkout.json()
    assert ask_body["intent"] == "checkout"
    assert ask_body["requires_clarification"] is True
    assert ask_body["metadata"]["order_data"] is None
    assert "confirm" in (ask_body.get("clarification_question") or ask_body["message"]).lower()

    # Confirm checkout explicitly
    confirm_checkout = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "Yes, confirm order"},
    )
    assert confirm_checkout.status_code == 200
    confirm_body = confirm_checkout.json()
    assert confirm_body["intent"] == "checkout"
    order_data = confirm_body["metadata"]["order_data"]
    assert order_data is not None
    assert order_data["payment_method"] == "cash_on_delivery"
    assert order_data["payment_status"] == "cod_pending"
    assert Decimal(str(order_data["total_amount"])) == Decimal("3200.00")
    assert confirm_body["metadata"]["suggested_route"] == "/order-confirmation"

    # 7. Order history via voice command
    hist_resp = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "Show my previous orders."},
    )
    assert hist_resp.status_code == 200
    assert hist_resp.json()["intent"] == "order_history"
    assert hist_resp.json()["metadata"]["suggested_route"] == "/orders"
    assert len(hist_resp.json()["metadata"]["orders"]) == 1

    # 8. Cancel latest order via voice command & verify stock restored
    cancel_resp = client.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"session_id": session_id, "message": "Cancel my order"},
    )
    assert cancel_resp.status_code == 200
    assert cancel_resp.json()["intent"] == "cancel_order"
    assert cancel_resp.json()["metadata"]["order_data"]["order_status"] == "cancelled"

    with db_session_factory() as db:
        stored_orders = db.scalars(select(Order).where(Order.user_id == user_id)).all()
        assert len(stored_orders) == 1
        assert stored_orders[0].status == "cancelled"
        chair_after = db.scalar(select(Product).where(Product.price == Decimal("3200.00")).limit(1))
        assert chair_after is not None
        assert chair_after.stock_quantity == initial_chair_stock
