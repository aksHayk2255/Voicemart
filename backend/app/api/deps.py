"""Shared FastAPI dependencies for authentication."""

import uuid
from typing import Optional

from fastapi import Depends, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.core.config import Settings, get_settings
from app.core.exceptions import AppException
from app.core.security import decode_access_token
from app.database.session import get_db
from app.models.user import User
from app.rag.rag_service import RagService
from app.services.gemini_service import GeminiService
from app.services.recommendation_service import get_shared_rag_service

_bearer_scheme = HTTPBearer(auto_error=False)


def get_current_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(_bearer_scheme),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> User:
    """Validate Bearer JWT and return the authenticated active User."""
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise AppException(
            message="Authentication credentials were not provided.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            error_code="not_authenticated",
        )

    payload = decode_access_token(credentials.credentials, settings=settings)

    try:
        user_id = uuid.UUID(str(payload["sub"]))
    except ValueError as exc:
        raise AppException(
            message="Invalid authentication token subject.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            error_code="invalid_token",
        ) from exc

    user = db.scalar(
        select(User)
        .options(selectinload(User.preference))
        .where(User.id == user_id)
    )
    if user is None:
        raise AppException(
            message="User account not found.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            error_code="user_not_found",
        )
    if not user.is_active:
        raise AppException(
            message="User account is inactive.",
            status_code=status.HTTP_403_FORBIDDEN,
            error_code="inactive_user",
        )
    return user


def require_admin(current_user: User = Depends(get_current_user)) -> User:
    """Require an authenticated user with administrator privileges."""
    if current_user.role != "admin":
        raise AppException(
            message="Administrator privileges are required for this operation.",
            status_code=status.HTTP_403_FORBIDDEN,
            error_code="admin_required",
        )
    return current_user


def get_gemini_service(
    settings: Settings = Depends(get_settings),
) -> GeminiService:
    """Provide a configured GeminiService instance for dependency injection."""
    return GeminiService(settings=settings)


def get_rag_service() -> RagService:
    """Provide the shared persistent FAISS RagService instance."""
    return get_shared_rag_service()
