"""Security utilities for Argon2 password hashing and JWT access tokens."""

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError, VerifyMismatchError
from fastapi import status
from jwt import ExpiredSignatureError, InvalidTokenError

from app.core.config import Settings, get_settings
from app.core.exceptions import AppException

_password_hasher = PasswordHasher()


def is_jwt_secret_configured(settings: Optional[Settings] = None) -> bool:
    """Return True when a non-placeholder JWT secret is present in settings."""
    cfg = settings or get_settings()
    secret = cfg.jwt_secret_key.strip()
    return bool(secret) and secret != "CHANGE_ME_IN_ENV"


def _require_jwt_secret(settings: Settings) -> str:
    if not is_jwt_secret_configured(settings):
        raise AppException(
            message="Authentication signing key is not configured on the server.",
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            error_code="auth_not_configured",
        )
    return settings.jwt_secret_key


def hash_password(plain_password: str) -> str:
    """Hash a plaintext password using Argon2id."""
    return _password_hasher.hash(plain_password)


def verify_password(plain_password: str, hashed_password: str) -> bool:
    """Verify a plaintext password against a stored Argon2 hash."""
    try:
        return _password_hasher.verify(hashed_password, plain_password)
    except (VerifyMismatchError, VerificationError, InvalidHashError):
        return False


def create_access_token(
    subject: str,
    settings: Optional[Settings] = None,
    expires_delta: Optional[timedelta] = None,
) -> str:
    """Generate a signed JWT access token for [subject] (user UUID)."""
    cfg = settings or get_settings()
    secret = _require_jwt_secret(cfg)
    now = datetime.now(timezone.utc)
    expire = now + (
        expires_delta
        if expires_delta is not None
        else timedelta(minutes=cfg.access_token_expire_minutes)
    )
    payload: Dict[str, Any] = {
        "sub": subject,
        "type": "access",
        "iat": int(now.timestamp()),
        "exp": int(expire.timestamp()),
    }
    return jwt.encode(payload, secret, algorithm=cfg.jwt_algorithm)


def decode_access_token(
    token: str,
    settings: Optional[Settings] = None,
) -> Dict[str, Any]:
    """Decode and validate a signed JWT access token."""
    cfg = settings or get_settings()
    secret = _require_jwt_secret(cfg)
    try:
        payload = jwt.decode(
            token,
            secret,
            algorithms=[cfg.jwt_algorithm],
            options={"require": ["sub", "exp", "iat"]},
        )
    except ExpiredSignatureError as exc:
        raise AppException(
            message="Authentication token has expired.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            error_code="token_expired",
        ) from exc
    except InvalidTokenError as exc:
        raise AppException(
            message="Invalid authentication token.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            error_code="invalid_token",
        ) from exc

    if payload.get("type") != "access" or not payload.get("sub"):
        raise AppException(
            message="Invalid authentication token.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            error_code="invalid_token",
        )
    return payload
