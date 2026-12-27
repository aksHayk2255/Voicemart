"""Add role to users and catalog metadata fields to categories and products.

Revision ID: 0003_catalog_fields_and_user_role
Revises: 0002_user_phone_and_preferences
Create Date: 2026-12-17
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "0003_catalog_and_user_role"
down_revision: Union[str, None] = "0002_user_phone_and_preferences"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column(
            "role",
            sa.String(length=32),
            nullable=False,
            server_default="customer",
        ),
    )
    op.create_check_constraint(
        "ck_users_role",
        "users",
        "role IN ('customer', 'admin')",
    )

    op.add_column(
        "categories",
        sa.Column("image_url", sa.String(length=500), nullable=True),
    )
    op.add_column(
        "categories",
        sa.Column(
            "is_active",
            sa.Boolean(),
            nullable=False,
            server_default=sa.true(),
        ),
    )

    op.add_column(
        "products",
        sa.Column(
            "discount_price",
            sa.Numeric(precision=12, scale=2),
            nullable=True,
        ),
    )
    op.add_column(
        "products",
        sa.Column("image_url", sa.String(length=500), nullable=True),
    )
    op.add_column(
        "products",
        sa.Column("rating", sa.Float(), nullable=True),
    )
    op.add_column(
        "products",
        sa.Column(
            "review_count",
            sa.Integer(),
            nullable=False,
            server_default="0",
        ),
    )
    op.add_column(
        "products",
        sa.Column(
            "is_featured",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
    )
    op.create_index("ix_products_brand", "products", ["brand"])
    op.create_check_constraint(
        "ck_products_discount_price_non_negative",
        "products",
        "discount_price IS NULL OR discount_price >= 0",
    )
    op.create_check_constraint(
        "ck_products_review_count_non_negative",
        "products",
        "review_count >= 0",
    )


def downgrade() -> None:
    op.drop_constraint(
        "ck_products_review_count_non_negative",
        "products",
        type_="check",
    )
    op.drop_constraint(
        "ck_products_discount_price_non_negative",
        "products",
        type_="check",
    )
    op.drop_index("ix_products_brand", table_name="products")
    op.drop_column("products", "is_featured")
    op.drop_column("products", "review_count")
    op.drop_column("products", "rating")
    op.drop_column("products", "image_url")
    op.drop_column("products", "discount_price")

    op.drop_column("categories", "is_active")
    op.drop_column("categories", "image_url")

    op.drop_constraint("ck_users_role", "users", type_="check")
    op.drop_column("users", "role")
