"""Service layer for user accessibility preferences and privacy/account management."""

from fastapi import status
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.exceptions import AppException
from app.core.security import verify_password
from app.models.knowledge import UserRecommendationPreference
from app.models.shopping import ConversationMessage, Order, ShoppingCart, ShoppingSession
from app.models.user import User, UserPreference
from app.schemas.user import (
    AccountDeletionResponse,
    UserDataSummaryResponse,
    UserPreferenceRead,
    UserPreferenceUpdate,
)


def get_or_create_user_preferences(
    db: Session,
    user: User,
) -> UserPreferenceRead:
    """Return the user's preferences, initializing defaults if absent."""
    pref = db.scalar(
        select(UserPreference).where(UserPreference.user_id == user.id)
    )
    if pref is None:
        pref = UserPreference(
            user_id=user.id,
            operating_mode="blind_accessibility",
            preferred_language="en-IN",
            speech_rate=0.5,
            voice_feedback_enabled=True,
            auto_speak_screens=True,
            high_contrast_enabled=True,
            theme_mode="system",
        )
        db.add(pref)
        db.commit()
        db.refresh(pref)
    return UserPreferenceRead.model_validate(pref)


def update_user_preferences(
    db: Session,
    user: User,
    payload: UserPreferenceUpdate,
) -> UserPreferenceRead:
    """Update persisted user accessibility and theme preferences."""
    pref = db.scalar(
        select(UserPreference).where(UserPreference.user_id == user.id)
    )
    if pref is None:
        pref = UserPreference(user_id=user.id)
        db.add(pref)

    updates = payload.model_dump(exclude_unset=True)
    for field_name, value in updates.items():
        setattr(pref, field_name, value)

    db.commit()
    db.refresh(pref)
    return UserPreferenceRead.model_validate(pref)


def get_user_data_summary(db: Session, user: User) -> UserDataSummaryResponse:
    """Return non-sensitive privacy summary of persisted user records."""
    sessions_count = int(
        db.scalar(select(func.count(ShoppingSession.id)).where(ShoppingSession.user_id == user.id))
        or 0
    )
    messages_count = int(
        db.scalar(
            select(func.count(ConversationMessage.id)).where(ConversationMessage.user_id == user.id)
        )
        or 0
    )
    orders_count = int(
        db.scalar(select(func.count(Order.id)).where(Order.user_id == user.id)) or 0
    )
    has_cart = (
        db.scalar(
            select(ShoppingCart.id).where(
                ShoppingCart.user_id == user.id, ShoppingCart.status == "active"
            )
        )
        is not None
    )
    rec_pref = db.scalar(
        select(UserRecommendationPreference).where(
            UserRecommendationPreference.user_id == user.id
        )
    )
    return UserDataSummaryResponse(
        user_id=user.id,
        role=user.role,
        retention_policy_days=get_settings().user_data_retention_days,
        shopping_sessions_count=sessions_count,
        conversation_messages_count=messages_count,
        orders_count=orders_count,
        has_active_cart=has_cart,
        personalization_enabled=rec_pref.personalization_enabled if rec_pref else True,
    )


def delete_user_account(
    db: Session,
    *,
    user: User,
    password: str,
    confirm_deletion: bool,
) -> AccountDeletionResponse:
    """Verify user password and permanently purge user account & associated personal data."""
    if not confirm_deletion:
        raise AppException(
            message="Explicit confirmation is required to delete your account.",
            status_code=status.HTTP_400_BAD_REQUEST,
            error_code="deletion_confirmation_required",
        )
    if not verify_password(password, user.hashed_password):
        raise AppException(
            message="Incorrect password. Account deletion cancelled.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            error_code="invalid_credentials",
        )

    sessions_count = int(
        db.scalar(select(func.count(ShoppingSession.id)).where(ShoppingSession.user_id == user.id))
        or 0
    )
    carts_count = int(
        db.scalar(select(func.count(ShoppingCart.id)).where(ShoppingCart.user_id == user.id))
        or 0
    )
    orders_count = int(
        db.scalar(select(func.count(Order.id)).where(Order.user_id == user.id)) or 0
    )

    managed = db.scalar(select(User).where(User.id == user.id))
    if managed is not None:
        db.delete(managed)
        db.commit()

    return AccountDeletionResponse(
        status="deleted",
        deleted_user_id=user.id,
        deleted_sessions=sessions_count,
        deleted_carts=carts_count,
        deleted_orders=orders_count,
    )
