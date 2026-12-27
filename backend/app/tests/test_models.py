"""Tests for SQLAlchemy ORM model metadata and relationships."""

from decimal import Decimal

from sqlalchemy import create_engine
from sqlalchemy.orm import Session

import app.models  # noqa: F401
from app.database.base import Base
from app.models import (
    Category,
    Order,
    OrderItem,
    Product,
    ShoppingSession,
    User,
    UserPreference,
)


def test_all_required_tables_registered() -> None:
    table_names = set(Base.metadata.tables.keys())
    expected = {
        "users",
        "user_preferences",
        "categories",
        "products",
        "shopping_sessions",
        "orders",
        "order_items",
    }
    assert expected.issubset(table_names)


def test_orm_relationships_with_in_memory_sqlite() -> None:
    engine = create_engine("sqlite:///:memory:")
    Base.metadata.create_all(engine)

    with Session(engine) as session:
        user = User(
            email="shopper@example.com",
            hashed_password="hashed-password-placeholder",
            full_name="Test Shopper",
        )
        pref = UserPreference(
            user=user,
            operating_mode="blind_accessibility",
            speech_rate=1.0,
        )
        category = Category(name="Groceries", slug="groceries")
        product = Product(
            category=category,
            sku="SKU-OAT-001",
            name="Organic Rolled Oats",
            description="Whole grain rolled oats, 1 kg pack.",
            spoken_summary="Organic Rolled Oats, 1 kilogram pack, 5 dollars 49 cents.",
            price=Decimal("5.49"),
            stock_quantity=25,
        )
        shopping_session = ShoppingSession(
            user=user,
            status="active",
            mode="blind_accessibility",
            initial_prompt="Find oats under 10 dollars",
            total_budget=Decimal("10.00"),
        )
        order = Order(
            user=user,
            shopping_session=shopping_session,
            status="pending",
            total_amount=Decimal("5.49"),
        )
        order_item = OrderItem(
            order=order,
            product=product,
            quantity=1,
            unit_price=Decimal("5.49"),
            line_total=Decimal("5.49"),
        )

        session.add_all([user, pref, category, product, shopping_session, order, order_item])
        session.commit()

        saved_order = session.get(Order, order.id)
        assert saved_order is not None
        assert len(saved_order.items) == 1
        assert saved_order.items[0].product.sku == "SKU-OAT-001"
