"""ORM models for Phase 11 product intelligence, variants, imports, observations, and audits."""

from datetime import datetime, timezone
from decimal import Decimal
from typing import TYPE_CHECKING, Any, Dict, List, Optional
import uuid

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    JSON,
    Numeric,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database.base import Base, UUIDTimestampMixin

if TYPE_CHECKING:
    from app.models.product import Product


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


class Brand(UUIDTimestampMixin, Base):
    """Canonical normalized brand registry managed by catalog administrators."""

    __tablename__ = "brands"

    name: Mapped[str] = mapped_column(String(120), unique=True, index=True, nullable=False)
    slug: Mapped[str] = mapped_column(String(140), unique=True, index=True, nullable=False)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)


class ProductVariant(UUIDTimestampMixin, Base):
    """Catalog variant (size, color, configuration) anchored to a canonical Product."""

    __tablename__ = "product_variants"
    __table_args__ = (
        CheckConstraint("price >= 0", name="ck_product_variants_price_non_neg"),
        CheckConstraint(
            "discount_price IS NULL OR discount_price >= 0",
            name="ck_product_variants_discount_non_neg",
        ),
        CheckConstraint("stock_quantity >= 0", name="ck_product_variants_stock_non_neg"),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("products.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    sku: Mapped[str] = mapped_column(String(64), unique=True, index=True, nullable=False)
    variant_name: Mapped[str] = mapped_column(String(160), nullable=False)
    color: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    size: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    attributes: Mapped[Optional[Dict[str, Any]]] = mapped_column(JSON, nullable=True)
    price: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    discount_price: Mapped[Optional[Decimal]] = mapped_column(Numeric(12, 2), nullable=True)
    stock_quantity: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    product: Mapped["Product"] = relationship(back_populates="variants")


class ExternalCatalogSource(UUIDTimestampMixin, Base):
    """Registered and authorized external or admin-uploaded catalog feed configuration."""

    __tablename__ = "external_catalog_sources"

    provider_key: Mapped[str] = mapped_column(String(64), unique=True, index=True, nullable=False)
    name: Mapped[str] = mapped_column(String(160), nullable=False)
    source_url: Mapped[Optional[str]] = mapped_column(String(500), nullable=True)
    is_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    is_authorized: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    trust_level: Mapped[str] = mapped_column(String(32), default="authorized_partner", nullable=False)
    config: Mapped[Optional[Dict[str, Any]]] = mapped_column(JSON, nullable=True)
    last_synced_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)


class ProductExternalMapping(UUIDTimestampMixin, Base):
    """Maps canonical PostgreSQL products to external provider IDs/SKUs to prevent duplicates."""

    __tablename__ = "product_external_mappings"
    __table_args__ = (
        UniqueConstraint(
            "provider_key",
            "external_product_id",
            name="uq_external_mapping_provider_ext_id",
        ),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("products.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    provider_key: Mapped[str] = mapped_column(String(64), index=True, nullable=False)
    external_product_id: Mapped[str] = mapped_column(String(120), nullable=False)
    external_sku: Mapped[Optional[str]] = mapped_column(String(64), index=True, nullable=True)
    source_provenance: Mapped[str] = mapped_column(String(255), nullable=False)
    last_imported_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=_utcnow,
        nullable=False,
    )

    product: Mapped["Product"] = relationship(back_populates="external_mappings")


class CatalogImportJob(UUIDTimestampMixin, Base):
    """Audit record of admin CSV/JSON/feed imports with failure & duplicate diagnostics."""

    __tablename__ = "catalog_import_jobs"
    __table_args__ = (
        CheckConstraint(
            "status IN ('completed', 'partial_failed', 'failed')",
            name="ck_catalog_import_jobs_status",
        ),
    )

    user_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"),
        index=True,
        nullable=True,
    )
    provider_key: Mapped[str] = mapped_column(String(64), index=True, nullable=False)
    source_name: Mapped[str] = mapped_column(String(255), nullable=False)
    status: Mapped[str] = mapped_column(String(32), default="completed", nullable=False)
    total_rows: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    created_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    updated_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    skipped_duplicates: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    failed_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    error_report: Mapped[Optional[List[Dict[str, Any]]]] = mapped_column(JSON, nullable=True)
    duplicate_candidates: Mapped[Optional[List[Dict[str, Any]]]] = mapped_column(JSON, nullable=True)


class ProductPriceObservation(UUIDTimestampMixin, Base):
    """Time-stamped price & stock observation stored separately from canonical Product.price."""

    __tablename__ = "product_price_observations"
    __table_args__ = (
        CheckConstraint("price >= 0", name="ck_price_obs_price_non_neg"),
        CheckConstraint(
            "previous_price IS NULL OR previous_price >= 0",
            name="ck_price_obs_prev_non_neg",
        ),
        CheckConstraint(
            "discount_price IS NULL OR discount_price >= 0",
            name="ck_price_obs_discount_non_neg",
        ),
        CheckConstraint("stock_quantity >= 0", name="ck_price_obs_stock_non_neg"),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("products.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    price: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    previous_price: Mapped[Optional[Decimal]] = mapped_column(Numeric(12, 2), nullable=True)
    discount_price: Mapped[Optional[Decimal]] = mapped_column(Numeric(12, 2), nullable=True)
    currency: Mapped[str] = mapped_column(String(3), default="INR", nullable=False)
    stock_quantity: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    availability_status: Mapped[str] = mapped_column(String(32), nullable=False)
    source: Mapped[str] = mapped_column(String(160), nullable=False)
    is_authorized_source: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    observed_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=_utcnow,
        index=True,
        nullable=False,
    )

    product: Mapped["Product"] = relationship(back_populates="price_observations")


class ProductReviewSummary(UUIDTimestampMixin, Base):
    """Verified review analytics sourced strictly from authorized feeds (never fabricated)."""

    __tablename__ = "product_review_summaries"
    __table_args__ = (
        CheckConstraint(
            "average_rating IS NULL OR (average_rating >= 0 AND average_rating <= 5)",
            name="ck_review_summary_rating_bounds",
        ),
        CheckConstraint("review_count >= 0", name="ck_review_summary_count_non_neg"),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("products.id", ondelete="CASCADE"),
        unique=True,
        index=True,
        nullable=False,
    )
    average_rating: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    review_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    positive_themes: Mapped[Optional[List[str]]] = mapped_column(JSON, nullable=True)
    negative_themes: Mapped[Optional[List[str]]] = mapped_column(JSON, nullable=True)
    common_complaints: Mapped[Optional[List[str]]] = mapped_column(JSON, nullable=True)
    verified_source: Mapped[str] = mapped_column(String(160), nullable=False)
    generated_summary: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    reviewed_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=_utcnow,
        nullable=False,
    )

    product: Mapped["Product"] = relationship(back_populates="review_summary")


class AdminAuditLog(UUIDTimestampMixin, Base):
    """Immutable audit trail for privileged catalog, import, and index operations."""

    __tablename__ = "admin_audit_logs"

    user_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"),
        index=True,
        nullable=True,
    )
    action: Mapped[str] = mapped_column(String(120), index=True, nullable=False)
    resource_type: Mapped[str] = mapped_column(String(80), nullable=False)
    resource_id: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    details: Mapped[Optional[Dict[str, Any]]] = mapped_column(JSON, nullable=True)
