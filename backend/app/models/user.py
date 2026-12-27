"""User and UserPreference ORM models."""

import uuid
from typing import TYPE_CHECKING, List, Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Float,
    ForeignKey,
    Numeric,
    String,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database.base import Base, UUIDTimestampMixin

if TYPE_CHECKING:
    from app.models.knowledge import UserRecommendationPreference
    from app.models.shopping import Order, ShoppingCart, ShoppingSession


class User(UUIDTimestampMixin, Base):
    """Registered VoiceMart AI user account."""

    __tablename__ = "users"
    __table_args__ = (
        CheckConstraint(
            "role IN ('customer', 'admin')",
            name="ck_users_role",
        ),
    )

    email: Mapped[str] = mapped_column(
        String(255),
        unique=True,
        index=True,
        nullable=False,
    )
    hashed_password: Mapped[str] = mapped_column(String(255), nullable=False)
    full_name: Mapped[str] = mapped_column(String(120), nullable=False)
    phone_number: Mapped[Optional[str]] = mapped_column(String(32), nullable=True)
    role: Mapped[str] = mapped_column(
        String(32),
        default="customer",
        nullable=False,
    )
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    is_verified: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)

    preference: Mapped[Optional["UserPreference"]] = relationship(
        back_populates="user",
        uselist=False,
        cascade="all, delete-orphan",
    )
    recommendation_preference: Mapped[Optional["UserRecommendationPreference"]] = relationship(
        back_populates="user",
        uselist=False,
        cascade="all, delete-orphan",
    )
    shopping_sessions: Mapped[List["ShoppingSession"]] = relationship(
        back_populates="user",
        cascade="all, delete-orphan",
    )
    shopping_carts: Mapped[List["ShoppingCart"]] = relationship(
        back_populates="user",
        cascade="all, delete-orphan",
    )
    orders: Mapped[List["Order"]] = relationship(
        back_populates="user",
        cascade="all, delete-orphan",
    )


class UserPreference(UUIDTimestampMixin, Base):
    """Accessibility, voice, theme, and shopping defaults for a user."""

    __tablename__ = "user_preferences"
    __table_args__ = (
        CheckConstraint(
            "operating_mode IN ('blind_accessibility', 'regular_shopping')",
            name="ck_user_preferences_operating_mode",
        ),
        CheckConstraint(
            "speech_rate >= 0.25 AND speech_rate <= 2.0",
            name="ck_user_preferences_speech_rate",
        ),
        CheckConstraint(
            "theme_mode IN ('system', 'light', 'dark')",
            name="ck_user_preferences_theme_mode",
        ),
        CheckConstraint(
            "default_budget IS NULL OR default_budget >= 0",
            name="ck_user_preferences_default_budget",
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
    )
    operating_mode: Mapped[str] = mapped_column(
        String(32),
        default="blind_accessibility",
        nullable=False,
    )
    preferred_language: Mapped[str] = mapped_column(
        String(16),
        default="en-IN",
        nullable=False,
    )
    speech_rate: Mapped[float] = mapped_column(Float, default=0.5, nullable=False)
    voice_feedback_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        nullable=False,
    )
    auto_speak_screens: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        nullable=False,
    )
    high_contrast_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        nullable=False,
    )
    theme_mode: Mapped[str] = mapped_column(
        String(16),
        default="system",
        nullable=False,
    )
    default_budget: Mapped[Optional[float]] = mapped_column(
        Numeric(12, 2),
        nullable=True,
    )

    user: Mapped["User"] = relationship(back_populates="preference")
