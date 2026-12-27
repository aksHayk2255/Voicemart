"""Service layer for user registration and JWT authentication."""

from fastapi import status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, selectinload

from app.core.config import Settings
from app.core.exceptions import AppException
from app.core.security import create_access_token, hash_password, verify_password
from app.models.user import User, UserPreference
from app.schemas.auth import AuthResponse, LoginRequest
from app.schemas.user import UserCreate, UserRead


def register_user(
    db: Session,
    payload: UserCreate,
    settings: Settings,
) -> AuthResponse:
    """Register a new user with hashed password, default preferences, and JWT."""
    existing = db.scalar(select(User).where(User.email == payload.email))
    if existing is not None:
        raise AppException(
            message="An account with this email already exists.",
            status_code=status.HTTP_409_CONFLICT,
            error_code="email_already_exists",
        )

    user = User(
        email=payload.email,
        hashed_password=hash_password(payload.password),
        full_name=payload.full_name,
        phone_number=payload.phone_number,
        role="customer",
        is_active=True,
        is_verified=False,
    )
    preference = UserPreference(
        user=user,
        operating_mode=payload.operating_mode,
        preferred_language="en-IN",
        speech_rate=0.5,
        voice_feedback_enabled=True,
        auto_speak_screens=payload.operating_mode == "blind_accessibility",
        high_contrast_enabled=payload.operating_mode == "blind_accessibility",
        theme_mode="system",
    )

    try:
        db.add(user)
        db.add(preference)
        db.commit()
        db.refresh(user)
    except IntegrityError as exc:
        db.rollback()
        raise AppException(
            message="An account with this email already exists.",
            status_code=status.HTTP_409_CONFLICT,
            error_code="email_already_exists",
        ) from exc

    token = create_access_token(subject=str(user.id), settings=settings)
    return AuthResponse(
        access_token=token,
        expires_in=settings.access_token_expire_minutes * 60,
        user=UserRead.model_validate(user),
    )


def authenticate_user(
    db: Session,
    payload: LoginRequest,
    settings: Settings,
) -> AuthResponse:
    """Authenticate an existing user by email & password and issue a JWT."""
    user = db.scalar(
        select(User)
        .options(selectinload(User.preference))
        .where(User.email == payload.email)
    )
    if user is None or not verify_password(payload.password, user.hashed_password):
        raise AppException(
            message="Invalid email or password.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            error_code="invalid_credentials",
        )

    if not user.is_active:
        raise AppException(
            message="User account is inactive.",
            status_code=status.HTTP_403_FORBIDDEN,
            error_code="inactive_user",
        )

    token = create_access_token(subject=str(user.id), settings=settings)
    return AuthResponse(
        access_token=token,
        expires_in=settings.access_token_expire_minutes * 60,
        user=UserRead.model_validate(user),
    )
