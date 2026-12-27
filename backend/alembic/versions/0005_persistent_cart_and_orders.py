"""Add shopping_carts, cart_items, and extend orders/order_items for Phase 9.

Revision ID: 0005_persistent_cart_and_orders
Revises: 0004_conversation_persistence
Create Date: 2026-12-18
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "0005_persistent_cart_and_orders"
down_revision: Union[str, None] = "0004_conversation_persistence"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "shopping_carts",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="active"),
        sa.CheckConstraint(
            "status IN ('active', 'checked_out', 'abandoned')",
            name="ck_shopping_carts_status",
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_shopping_carts_user_id", "shopping_carts", ["user_id"])
    op.create_index(
        "ix_shopping_carts_one_active_per_user",
        "shopping_carts",
        ["user_id"],
        unique=True,
        postgresql_where=sa.text("status = 'active'"),
        sqlite_where=sa.text("status = 'active'"),
    )

    op.create_table(
        "cart_items",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("cart_id", sa.Uuid(), nullable=False),
        sa.Column("product_id", sa.Uuid(), nullable=False),
        sa.Column("quantity", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("unit_price", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.CheckConstraint("quantity > 0", name="ck_cart_items_quantity_positive"),
        sa.CheckConstraint(
            "unit_price >= 0",
            name="ck_cart_items_unit_price_non_negative",
        ),
        sa.ForeignKeyConstraint(["cart_id"], ["shopping_carts.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["product_id"], ["products.id"], ondelete="RESTRICT"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("cart_id", "product_id", name="uq_cart_items_cart_product"),
    )
    op.create_index("ix_cart_items_cart_id", "cart_items", ["cart_id"])
    op.create_index("ix_cart_items_product_id", "cart_items", ["product_id"])

    # Extend orders with order_number, subtotal, discount, payment fields, idempotency_key
    op.add_column(
        "orders",
        sa.Column(
            "order_number",
            sa.String(length=32),
            nullable=False,
            server_default="VM-LEGACY",
        ),
    )
    op.execute("UPDATE orders SET order_number = 'VM-' || UPPER(SUBSTR(CAST(id AS TEXT), 1, 8))")
    op.create_index("ix_orders_order_number", "orders", ["order_number"], unique=True)

    op.add_column(
        "orders",
        sa.Column(
            "subtotal",
            sa.Numeric(precision=12, scale=2),
            nullable=False,
            server_default="0.00",
        ),
    )
    op.add_column(
        "orders",
        sa.Column(
            "discount",
            sa.Numeric(precision=12, scale=2),
            nullable=False,
            server_default="0.00",
        ),
    )
    op.add_column(
        "orders",
        sa.Column(
            "payment_method",
            sa.String(length=32),
            nullable=False,
            server_default="cash_on_delivery",
        ),
    )
    op.add_column(
        "orders",
        sa.Column(
            "payment_status",
            sa.String(length=32),
            nullable=False,
            server_default="pending",
        ),
    )
    op.add_column(
        "orders",
        sa.Column("recipient_name", sa.String(length=120), nullable=True),
    )
    op.add_column(
        "orders",
        sa.Column("phone_number", sa.String(length=32), nullable=True),
    )
    op.add_column(
        "orders",
        sa.Column("idempotency_key", sa.String(length=128), nullable=True),
    )

    op.create_check_constraint(
        "ck_orders_payment_method",
        "orders",
        "payment_method IN ('cash_on_delivery', 'simulated_online_payment')",
    )
    op.create_check_constraint(
        "ck_orders_payment_status",
        "orders",
        "payment_status IN ('pending', 'simulated_success', 'failed', 'cod_pending')",
    )
    op.create_check_constraint(
        "ck_orders_subtotal_non_negative",
        "orders",
        "subtotal >= 0",
    )
    op.create_check_constraint(
        "ck_orders_discount_non_negative",
        "orders",
        "discount >= 0",
    )
    op.create_unique_constraint(
        "uq_orders_user_idempotency_key",
        "orders",
        ["user_id", "idempotency_key"],
    )

    op.add_column(
        "order_items",
        sa.Column("product_name_snapshot", sa.String(length=200), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("order_items", "product_name_snapshot")
    op.drop_constraint("uq_orders_user_idempotency_key", "orders", type_="unique")
    op.drop_constraint("ck_orders_discount_non_negative", "orders", type_="check")
    op.drop_constraint("ck_orders_subtotal_non_negative", "orders", type_="check")
    op.drop_constraint("ck_orders_payment_status", "orders", type_="check")
    op.drop_constraint("ck_orders_payment_method", "orders", type_="check")
    op.drop_column("orders", "idempotency_key")
    op.drop_column("orders", "phone_number")
    op.drop_column("orders", "recipient_name")
    op.drop_column("orders", "payment_status")
    op.drop_column("orders", "payment_method")
    op.drop_column("orders", "discount")
    op.drop_column("orders", "subtotal")
    op.drop_index("ix_orders_order_number", table_name="orders")
    op.drop_column("orders", "order_number")

    op.drop_index("ix_cart_items_product_id", table_name="cart_items")
    op.drop_index("ix_cart_items_cart_id", table_name="cart_items")
    op.drop_table("cart_items")
    op.drop_index("ix_shopping_carts_one_active_per_user", table_name="shopping_carts")
    op.drop_index("ix_shopping_carts_user_id", table_name="shopping_carts")
    op.drop_table("shopping_carts")
