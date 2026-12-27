"""Comprehensive automated tests for Phase 5 auth, JWT, and preferences APIs."""

from datetime import timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

import app.models  # noqa: F401
from app.core.config import Settings, get_settings
from app.core.security import create_access_token, decode_access_token
from app.database.base import Base
from app.database.session import get_db
from app.main import app


@pytest.fixture()
def test_settings() -> Settings:
    return Settings(
        environment="test",
        database_url="sqlite:///:memory:",
        jwt_secret_key="test-only-signing-secret-with-sufficient-entropy-0123456789",
        jwt_algorithm="HS256",
        access_token_expire_minutes=30,
    )


@pytest.fixture()
def client(test_settings: Settings):
    engine = create_engine(
        "sqlite:///:memory:",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    TestingSessionLocal = sessionmaker(
        bind=engine,
        autocommit=False,
        autoflush=False,
        expire_on_commit=False,
    )
    Base.metadata.create_all(bind=engine)

    def override_get_db():
        db: Session = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    def override_get_settings() -> Settings:
        return test_settings

    app.dependency_overrides[get_db] = override_get_db
    app.dependency_overrides[get_settings] = override_get_settings

    with TestClient(app) as test_client:
        yield test_client

    app.dependency_overrides.clear()
    Base.metadata.drop_all(bind=engine)


def _register_sample(client: TestClient, email: str = "aarav@example.com"):
    return client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Aarav Sharma",
            "email": email,
            "phone_number": "+91 98765 43210",
            "password": "Password123",
            "operating_mode": "blind_accessibility",
        },
    )


def test_successful_registration_and_no_password_leak(client: TestClient) -> None:
    response = _register_sample(client)
    assert response.status_code == 201
    data = response.json()

    assert data["token_type"] == "bearer"
    assert data["access_token"]
    assert data["user"]["email"] == "aarav@example.com"
    assert data["user"]["full_name"] == "Aarav Sharma"
    assert data["user"]["phone_number"] == "+91 98765 43210"
    assert "hashed_password" not in data["user"]
    assert "password" not in data["user"]
    assert data["user"]["preference"]["operating_mode"] == "blind_accessibility"


def test_duplicate_email_rejection(client: TestClient) -> None:
    first = _register_sample(client, email="dup@example.com")
    assert first.status_code == 201

    second = _register_sample(client, email="DUP@example.com")
    assert second.status_code == 409
    assert second.json()["error"]["code"] == "email_already_exists"


def test_invalid_email_rejection(client: TestClient) -> None:
    response = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Aarav Sharma",
            "email": "not-an-email",
            "password": "Password123",
        },
    )
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"


def test_weak_password_rejection(client: TestClient) -> None:
    # Too short
    short_resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Aarav Sharma",
            "email": "weak1@example.com",
            "password": "Ab1",
        },
    )
    assert short_resp.status_code == 422

    # Letters only (no digit)
    no_digit_resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Aarav Sharma",
            "email": "weak2@example.com",
            "password": "OnlyLettersPassword",
        },
    )
    assert no_digit_resp.status_code == 422


def test_successful_login_and_incorrect_password_rejection(
    client: TestClient,
) -> None:
    reg = _register_sample(client, email="login@example.com")
    assert reg.status_code == 201

    login_ok = client.post(
        "/api/v1/auth/login",
        json={"email": "login@example.com", "password": "Password123"},
    )
    assert login_ok.status_code == 200
    body = login_ok.json()
    assert body["access_token"]
    assert body["user"]["email"] == "login@example.com"
    assert "hashed_password" not in body["user"]

    login_bad = client.post(
        "/api/v1/auth/login",
        json={"email": "login@example.com", "password": "WrongPassword1"},
    )
    assert login_bad.status_code == 401
    assert login_bad.json()["error"]["code"] == "invalid_credentials"


def test_jwt_token_generation_and_profile_retrieval(
    client: TestClient, test_settings: Settings
) -> None:
    reg = _register_sample(client, email="me@example.com")
    token = reg.json()["access_token"]
    user_id = reg.json()["user"]["id"]

    decoded = decode_access_token(token, settings=test_settings)
    assert decoded["sub"] == user_id
    assert decoded["type"] == "access"

    me_resp = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert me_resp.status_code == 200
    me = me_resp.json()
    assert me["email"] == "me@example.com"
    assert "hashed_password" not in me


def test_invalid_and_expired_token_rejection(
    client: TestClient, test_settings: Settings
) -> None:
    missing = client.get("/api/v1/auth/me")
    assert missing.status_code == 401

    invalid = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": "Bearer not.a.valid.jwt"},
    )
    assert invalid.status_code == 401
    assert invalid.json()["error"]["code"] == "invalid_token"

    reg = _register_sample(client, email="expired@example.com")
    user_id = reg.json()["user"]["id"]
    expired_token = create_access_token(
        subject=user_id,
        settings=test_settings,
        expires_delta=timedelta(minutes=-5),
    )

    expired_resp = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {expired_token}"},
    )
    assert expired_resp.status_code == 401
    assert expired_resp.json()["error"]["code"] == "token_expired"


def test_preferences_retrieval_and_updates(client: TestClient) -> None:
    reg = _register_sample(client, email="prefs@example.com")
    token = reg.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    get_resp = client.get("/api/v1/users/me/preferences", headers=headers)
    assert get_resp.status_code == 200
    prefs = get_resp.json()
    assert prefs["operating_mode"] == "blind_accessibility"
    assert prefs["voice_feedback_enabled"] is True
    assert prefs["auto_speak_screens"] is True
    assert prefs["preferred_language"] == "en-IN"
    assert prefs["theme_mode"] == "system"

    put_resp = client.put(
        "/api/v1/users/me/preferences",
        headers=headers,
        json={
            "operating_mode": "regular_shopping",
            "voice_feedback_enabled": False,
            "auto_speak_screens": False,
            "preferred_language": "hi-IN",
            "speech_rate": 0.75,
            "theme_mode": "dark",
        },
    )
    assert put_resp.status_code == 200
    updated = put_resp.json()
    assert updated["operating_mode"] == "regular_shopping"
    assert updated["voice_feedback_enabled"] is False
    assert updated["auto_speak_screens"] is False
    assert updated["preferred_language"] == "hi-IN"
    assert updated["speech_rate"] == 0.75
    assert updated["theme_mode"] == "dark"

    # Re-read to confirm persistence
    reread = client.get("/api/v1/users/me/preferences", headers=headers)
    assert reread.status_code == 200
    assert reread.json()["theme_mode"] == "dark"

    # Invalid value rejection
    bad_put = client.put(
        "/api/v1/users/me/preferences",
        headers=headers,
        json={"speech_rate": 5.0},
    )
    assert bad_put.status_code == 422
