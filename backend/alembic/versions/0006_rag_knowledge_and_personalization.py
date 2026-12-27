"""Add product_knowledge_documents and user_recommendation_preferences for Phase 10.

Revision ID: 0006_rag_knowledge_and_personalization
Revises: 0005_persistent_cart_and_orders
Create Date: 2026-12-18
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "0006_rag_and_personalization"
down_revision: Union[str, None] = "0005_persistent_cart_and_orders"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "product_knowledge_documents",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("title", sa.String(length=255), nullable=False),
        sa.Column("content", sa.Text(), nullable=False),
        sa.Column("category_id", sa.Uuid(), nullable=True),
        sa.Column("product_id", sa.Uuid(), nullable=True),
        sa.Column("source", sa.String(length=255), nullable=False),
        sa.Column(
            "source_type",
            sa.String(length=64),
            nullable=False,
            server_default="accessibility_guide",
        ),
        sa.Column("use_cases", sa.JSON(), nullable=True),
        sa.Column("advantages", sa.JSON(), nullable=True),
        sa.Column("limitations", sa.JSON(), nullable=True),
        sa.Column("version", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.CheckConstraint("version >= 1", name="ck_knowledge_docs_version_pos"),
        sa.CheckConstraint(
            "source_type IN ('verified_catalog', 'manufacturer_spec', 'accessibility_guide', 'curated_editorial')",
            name="ck_knowledge_docs_source_type",
        ),
        sa.ForeignKeyConstraint(["category_id"], ["categories.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["product_id"], ["products.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_product_knowledge_documents_title",
        "product_knowledge_documents",
        ["title"],
        unique=False,
    )
    op.create_index(
        "ix_product_knowledge_documents_category_id",
        "product_knowledge_documents",
        ["category_id"],
        unique=False,
    )
    op.create_index(
        "ix_product_knowledge_documents_product_id",
        "product_knowledge_documents",
        ["product_id"],
        unique=False,
    )

    op.create_table(
        "user_recommendation_preferences",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("preferred_categories", sa.JSON(), nullable=True),
        sa.Column("preferred_brands", sa.JSON(), nullable=True),
        sa.Column("typical_budget", sa.Numeric(precision=12, scale=2), nullable=True),
        sa.Column("min_price_preference", sa.Numeric(precision=12, scale=2), nullable=True),
        sa.Column("max_price_preference", sa.Numeric(precision=12, scale=2), nullable=True),
        sa.Column("previously_viewed_categories", sa.JSON(), nullable=True),
        sa.Column("explicit_preferences", sa.JSON(), nullable=True),
        sa.Column(
            "personalization_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.true(),
        ),
        sa.CheckConstraint(
            "typical_budget IS NULL OR typical_budget >= 0",
            name="ck_user_rec_pref_typical_budget",
        ),
        sa.CheckConstraint(
            "min_price_preference IS NULL OR min_price_preference >= 0",
            name="ck_user_rec_pref_min_price",
        ),
        sa.CheckConstraint(
            "max_price_preference IS NULL OR max_price_preference >= 0",
            name="ck_user_rec_pref_max_price",
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("user_id"),
    )
    op.create_index(
        "ix_user_recommendation_preferences_user_id",
        "user_recommendation_preferences",
        ["user_id"],
        unique=True,
    )


def downgrade() -> None:
    op.drop_index(
        "ix_user_recommendation_preferences_user_id",
        table_name="user_recommendation_preferences",
    )
    op.drop_table("user_recommendation_preferences")
    op.drop_index(
        "ix_product_knowledge_documents_product_id",
        table_name="product_knowledge_documents",
    )
    op.drop_index(
        "ix_product_knowledge_documents_category_id",
        table_name="product_knowledge_documents",
    )
    op.drop_index(
        "ix_product_knowledge_documents_title",
        table_name="product_knowledge_documents",
    )
    op.drop_table("product_knowledge_documents")
