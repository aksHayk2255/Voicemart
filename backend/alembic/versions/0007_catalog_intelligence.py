"""Add Phase 11 product intelligence, variants, external imports, observations, reviews & audit logs.

Revision ID: 0007_catalog_intelligence
Revises: 0006_rag_and_personalization
Create Date: 2026-12-18
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "0007_catalog_intelligence"
down_revision: Union[str, None] = "0006_rag_and_personalization"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "brands",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("name", sa.String(length=120), nullable=False),
        sa.Column("slug", sa.String(length=140), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("name"),
        sa.UniqueConstraint("slug"),
    )
    op.create_index("ix_brands_name", "brands", ["name"], unique=True)
    op.create_index("ix_brands_slug", "brands", ["slug"], unique=True)

    op.create_table(
        "product_variants",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("product_id", sa.Uuid(), nullable=False),
        sa.Column("sku", sa.String(length=64), nullable=False),
        sa.Column("variant_name", sa.String(length=160), nullable=False),
        sa.Column("color", sa.String(length=64), nullable=True),
        sa.Column("size", sa.String(length=64), nullable=True),
        sa.Column("attributes", sa.JSON(), nullable=True),
        sa.Column("price", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("discount_price", sa.Numeric(precision=12, scale=2), nullable=True),
        sa.Column("stock_quantity", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.CheckConstraint("price >= 0", name="ck_product_variants_price_non_neg"),
        sa.CheckConstraint(
            "discount_price IS NULL OR discount_price >= 0",
            name="ck_product_variants_discount_non_neg",
        ),
        sa.CheckConstraint("stock_quantity >= 0", name="ck_product_variants_stock_non_neg"),
        sa.ForeignKeyConstraint(["product_id"], ["products.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("sku"),
    )
    op.create_index("ix_product_variants_product_id", "product_variants", ["product_id"], unique=False)
    op.create_index("ix_product_variants_sku", "product_variants", ["sku"], unique=True)

    op.create_table(
        "external_catalog_sources",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("provider_key", sa.String(length=64), nullable=False),
        sa.Column("name", sa.String(length=160), nullable=False),
        sa.Column("source_url", sa.String(length=500), nullable=True),
        sa.Column("is_enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("is_authorized", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("trust_level", sa.String(length=32), nullable=False, server_default="authorized_partner"),
        sa.Column("config", sa.JSON(), nullable=True),
        sa.Column("last_synced_at", sa.DateTime(timezone=True), nullable=True),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("provider_key"),
    )
    op.create_index(
        "ix_external_catalog_sources_provider_key",
        "external_catalog_sources",
        ["provider_key"],
        unique=True,
    )

    op.create_table(
        "product_external_mappings",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("product_id", sa.Uuid(), nullable=False),
        sa.Column("provider_key", sa.String(length=64), nullable=False),
        sa.Column("external_product_id", sa.String(length=120), nullable=False),
        sa.Column("external_sku", sa.String(length=64), nullable=True),
        sa.Column("source_provenance", sa.String(length=255), nullable=False),
        sa.Column("last_imported_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["product_id"], ["products.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("provider_key", "external_product_id", name="uq_external_mapping_provider_ext_id"),
    )
    op.create_index("ix_product_external_mappings_product_id", "product_external_mappings", ["product_id"], unique=False)
    op.create_index("ix_product_external_mappings_provider_key", "product_external_mappings", ["provider_key"], unique=False)
    op.create_index("ix_product_external_mappings_external_sku", "product_external_mappings", ["external_sku"], unique=False)

    op.create_table(
        "catalog_import_jobs",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=True),
        sa.Column("provider_key", sa.String(length=64), nullable=False),
        sa.Column("source_name", sa.String(length=255), nullable=False),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="completed"),
        sa.Column("total_rows", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("created_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("updated_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("skipped_duplicates", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("failed_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("error_report", sa.JSON(), nullable=True),
        sa.Column("duplicate_candidates", sa.JSON(), nullable=True),
        sa.CheckConstraint(
            "status IN ('completed', 'partial_failed', 'failed')",
            name="ck_catalog_import_jobs_status",
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_catalog_import_jobs_user_id", "catalog_import_jobs", ["user_id"], unique=False)
    op.create_index("ix_catalog_import_jobs_provider_key", "catalog_import_jobs", ["provider_key"], unique=False)

    op.create_table(
        "product_price_observations",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("product_id", sa.Uuid(), nullable=False),
        sa.Column("price", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("previous_price", sa.Numeric(precision=12, scale=2), nullable=True),
        sa.Column("discount_price", sa.Numeric(precision=12, scale=2), nullable=True),
        sa.Column("currency", sa.String(length=3), nullable=False, server_default="INR"),
        sa.Column("stock_quantity", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("availability_status", sa.String(length=32), nullable=False),
        sa.Column("source", sa.String(length=160), nullable=False),
        sa.Column("is_authorized_source", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("observed_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("price >= 0", name="ck_price_obs_price_non_neg"),
        sa.CheckConstraint("previous_price IS NULL OR previous_price >= 0", name="ck_price_obs_prev_non_neg"),
        sa.CheckConstraint("discount_price IS NULL OR discount_price >= 0", name="ck_price_obs_discount_non_neg"),
        sa.CheckConstraint("stock_quantity >= 0", name="ck_price_obs_stock_non_neg"),
        sa.ForeignKeyConstraint(["product_id"], ["products.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_product_price_observations_product_id", "product_price_observations", ["product_id"], unique=False)
    op.create_index("ix_product_price_observations_observed_at", "product_price_observations", ["observed_at"], unique=False)

    op.create_table(
        "product_review_summaries",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("product_id", sa.Uuid(), nullable=False),
        sa.Column("average_rating", sa.Float(), nullable=True),
        sa.Column("review_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("positive_themes", sa.JSON(), nullable=True),
        sa.Column("negative_themes", sa.JSON(), nullable=True),
        sa.Column("common_complaints", sa.JSON(), nullable=True),
        sa.Column("verified_source", sa.String(length=160), nullable=False),
        sa.Column("generated_summary", sa.Text(), nullable=True),
        sa.Column("reviewed_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("average_rating IS NULL OR (average_rating >= 0 AND average_rating <= 5)", name="ck_review_summary_rating_bounds"),
        sa.CheckConstraint("review_count >= 0", name="ck_review_summary_count_non_neg"),
        sa.ForeignKeyConstraint(["product_id"], ["products.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("product_id"),
    )
    op.create_index("ix_product_review_summaries_product_id", "product_review_summaries", ["product_id"], unique=True)

    op.create_table(
        "admin_audit_logs",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=True),
        sa.Column("action", sa.String(length=120), nullable=False),
        sa.Column("resource_type", sa.String(length=80), nullable=False),
        sa.Column("resource_id", sa.String(length=120), nullable=True),
        sa.Column("details", sa.JSON(), nullable=True),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_admin_audit_logs_user_id", "admin_audit_logs", ["user_id"], unique=False)
    op.create_index("ix_admin_audit_logs_action", "admin_audit_logs", ["action"], unique=False)


def downgrade() -> None:
    op.drop_index("ix_admin_audit_logs_action", table_name="admin_audit_logs")
    op.drop_index("ix_admin_audit_logs_user_id", table_name="admin_audit_logs")
    op.drop_table("admin_audit_logs")
    op.drop_index("ix_product_review_summaries_product_id", table_name="product_review_summaries")
    op.drop_table("product_review_summaries")
    op.drop_index("ix_product_price_observations_observed_at", table_name="product_price_observations")
    op.drop_index("ix_product_price_observations_product_id", table_name="product_price_observations")
    op.drop_table("product_price_observations")
    op.drop_index("ix_catalog_import_jobs_provider_key", table_name="catalog_import_jobs")
    op.drop_index("ix_catalog_import_jobs_user_id", table_name="catalog_import_jobs")
    op.drop_table("catalog_import_jobs")
    op.drop_index("ix_product_external_mappings_external_sku", table_name="product_external_mappings")
    op.drop_index("ix_product_external_mappings_provider_key", table_name="product_external_mappings")
    op.drop_index("ix_product_external_mappings_product_id", table_name="product_external_mappings")
    op.drop_table("product_external_mappings")
    op.drop_index("ix_external_catalog_sources_provider_key", table_name="external_catalog_sources")
    op.drop_table("external_catalog_sources")
    op.drop_index("ix_product_variants_sku", table_name="product_variants")
    op.drop_index("ix_product_variants_product_id", table_name="product_variants")
    op.drop_table("product_variants")
    op.drop_index("ix_brands_slug", table_name="brands")
    op.drop_index("ix_brands_name", table_name="brands")
    op.drop_table("brands")
