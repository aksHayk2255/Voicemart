"""Product Knowledge Base and User Recommendation Personalization ORM models."""

import uuid
from decimal import Decimal
from typing import TYPE_CHECKING, Any, Dict, List, Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    ForeignKey,
    Integer,
    JSON,
    Numeric,
    String,
    Text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database.base import Base, UUIDTimestampMixin

if TYPE_CHECKING:
    from app.models.product import Category, Product
    from app.models.user import User


class ProductKnowledgeDocument(UUIDTimestampMixin, Base):
    """Verified product knowledge document with traceable provenance for RAG retrieval."""

    __tablename__ = "product_knowledge_documents"
    __table_args__ = (
        CheckConstraint("version >= 1", name="ck_knowledge_docs_version_pos"),
        CheckConstraint(
            "source_type IN ('verified_catalog', 'manufacturer_spec', 'accessibility_guide', 'curated_editorial')",
            name="ck_knowledge_docs_source_type",
        ),
    )

    title: Mapped[str] = mapped_column(String(255), index=True, nullable=False)
    content: Mapped[str] = mapped_column(Text, nullable=False)
    category_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        ForeignKey("categories.id", ondelete="SET NULL"),
        index=True,
        nullable=True,
    )
    product_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        ForeignKey("products.id", ondelete="CASCADE"),
        index=True,
        nullable=True,
    )
    source: Mapped[str] = mapped_column(String(255), nullable=False)
    source_type: Mapped[str] = mapped_column(
        String(64),
        default="accessibility_guide",
        nullable=False,
    )
    use_cases: Mapped[Optional[List[str]]] = mapped_column(JSON, nullable=True)
    advantages: Mapped[Optional[List[str]]] = mapped_column(JSON, nullable=True)
    limitations: Mapped[Optional[List[str]]] = mapped_column(JSON, nullable=True)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    category: Mapped[Optional["Category"]] = relationship()
    product: Mapped[Optional["Product"]] = relationship()


class UserRecommendationPreference(UUIDTimestampMixin, Base):
    """Non-sensitive explicit and session-derived personalization signals per user."""

    __tablename__ = "user_recommendation_preferences"
    __table_args__ = (
        CheckConstraint(
            "typical_budget IS NULL OR typical_budget >= 0",
            name="ck_user_rec_pref_typical_budget",
        ),
        CheckConstraint(
            "min_price_preference IS NULL OR min_price_preference >= 0",
            name="ck_user_rec_pref_min_price",
        ),
        CheckConstraint(
            "max_price_preference IS NULL OR max_price_preference >= 0",
            name="ck_user_rec_pref_max_price",
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        index=True,
        nullable=False,
    )
    preferred_categories: Mapped[Optional[List[str]]] = mapped_column(JSON, nullable=True)
    preferred_brands: Mapped[Optional[List[str]]] = mapped_column(JSON, nullable=True)
    typical_budget: Mapped[Optional[Decimal]] = mapped_column(Numeric(12, 2), nullable=True)
    min_price_preference: Mapped[Optional[Decimal]] = mapped_column(Numeric(12, 2), nullable=True)
    max_price_preference: Mapped[Optional[Decimal]] = mapped_column(Numeric(12, 2), nullable=True)
    previously_viewed_categories: Mapped[Optional[List[str]]] = mapped_column(
        JSON,
        nullable=True,
    )
    explicit_preferences: Mapped[Optional[Dict[str, Any]]] = mapped_column(
        JSON,
        nullable=True,
    )
    personalization_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        nullable=False,
    )

    user: Mapped["User"] = relationship(back_populates="recommendation_preference")
