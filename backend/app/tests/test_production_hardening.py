"""Phase 12 Production Hardening, Security, FAISS Recovery, Privacy, and Performance Tests."""

from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
import time
import uuid

from fastapi.testclient import TestClient
from pydantic import ValidationError
import pytest
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

from app.core.config import Settings
from app.core.logging import scrub_sensitive_text
from app.core.rate_limit import SlidingWindowRateLimiter, classify_rate_limit_bucket
from app.database.base import Base
from app.database.seed import seed_catalog
from app.database.session import get_db
from app.main import create_application
from app.rag.index_manager import RagIndexManager


def test_production_config_validation_rejects_insecure_defaults() -> None:
    with pytest.raises(ValidationError, match="JWT_SECRET_KEY"):
        Settings(
            environment="production",
            jwt_secret_key="CHANGE_ME_IN_ENV",
            database_url="postgresql+psycopg://user:pass@db.example.com:5432/voicemart",
            cors_origins=["https://app.voicemart.example.com"],
        )

    with pytest.raises(ValidationError, match="DATABASE_URL"):
        Settings(
            environment="production",
            jwt_secret_key="X" * 40,
            database_url="sqlite:///./local.db",
            cors_origins=["https://app.voicemart.example.com"],
        )

    with pytest.raises(ValidationError, match="CORS_ORIGINS"):
        Settings(
            environment="production",
            jwt_secret_key="X" * 40,
            database_url="postgresql+psycopg://user:pass@db.example.com:5432/voicemart",
            cors_origins=["*"],
        )

    prod = Settings(
        environment="production",
        debug=True,
        jwt_secret_key="S" * 48,
        database_url="postgres://user:pass@db.example.com:5432/voicemart?sslmode=require",
        db_ssl_mode="require",
        cors_origins=["https://admin.voicemart.example.com"],
    )
    assert prod.is_production is True
    assert prod.debug is False
    assert prod.db_ssl_mode == "require"
    assert prod.database_url.startswith("postgresql+psycopg://")

    pg_std = Settings(
        environment="production",
        jwt_secret_key="S" * 48,
        database_url="postgresql://user:pass@dpg-123.oregon-postgres.render.com/voicemart_ai",
        cors_origins=["https://admin.voicemart.example.com"],
    )
    assert pg_std.database_url == "postgresql+psycopg://user:pass@dpg-123.oregon-postgres.render.com/voicemart_ai"


def test_log_scrubbing_and_rate_limiter_buckets() -> None:
    raw = (
        'Gemini error key=AIzaSySecretKey1234567890 Bearer eyJhbGciOi.abc.def '
        'db=postgresql+psycopg://postgres:TopSecret@db.example.com:5432/voicemart '
        '{"password": "MyPassword123"}'
    )
    scrubbed = scrub_sensitive_text(raw)
    assert "AIzaSySecretKey1234567890" not in scrubbed
    assert "eyJhbGciOi" not in scrubbed
    assert "TopSecret" not in scrubbed
    assert "MyPassword123" not in scrubbed

    limiter = SlidingWindowRateLimiter(window_seconds=60)
    assert classify_rate_limit_bucket("/api/v1/auth/login", "/api/v1") == "login"
    assert classify_rate_limit_bucket("/api/v1/auth/register", "/api/v1") == "register"
    assert classify_rate_limit_bucket("/api/v1/assistant/chat", "/api/v1") == "assistant"
    assert classify_rate_limit_bucket("/api/v1/admin/catalog/imports/csv", "/api/v1") == "catalog_import"
    assert classify_rate_limit_bucket("/api/v1/orders/checkout", "/api/v1") == "checkout"

    for _ in range(2):
        ok, _ = limiter.check("login", "198.51.100.5", 2)
        assert ok is True
    blocked, retry_after = limiter.check("login", "198.51.100.5", 2)
    assert blocked is False and retry_after >= 1


def test_production_app_security_headers_docs_policy_and_readiness(monkeypatch: pytest.MonkeyPatch) -> None:
    from app.core import config as config_mod

    prod_cfg = Settings(
        environment="production",
        jwt_secret_key="P" * 48,
        database_url="postgresql+psycopg://user:pass@127.0.0.1:5432/voicemart",
        cors_origins=["https://app.voicemart.example.com"],
        expose_docs_in_production=False,
        rate_limit_login_per_minute=2,
    )
    monkeypatch.setattr(config_mod, "get_settings", lambda: prod_cfg)
    monkeypatch.setattr("app.main.get_settings", lambda: prod_cfg)
    monkeypatch.setattr("app.api.v1.endpoints.health.get_settings", lambda: prod_cfg)

    prod_app = create_application()
    client = TestClient(prod_app)

    # Docs disabled in production
    assert client.get("/api/v1/docs").status_code == 404
    assert client.get("/api/v1/openapi.json").status_code == 404

    # Health includes metrics & security headers
    h = client.get("/api/v1/health")
    assert h.status_code == 200
    assert h.headers.get("X-Content-Type-Options") == "nosniff"
    assert h.headers.get("X-Frame-Options") == "DENY"
    assert h.headers.get("X-Request-ID")
    assert "metrics" in h.json()
    assert "faiss_index" in h.json()

    # Readiness probe returns 503 when DB check fails
    monkeypatch.setattr("app.services.health_service.check_database_connection", lambda: False)
    ready_fail = client.get("/api/v1/health/ready")
    assert ready_fail.status_code == 503

    monkeypatch.setattr("app.services.health_service.check_database_connection", lambda: True)
    ready_ok = client.get("/api/v1/health/ready")
    assert ready_ok.status_code == 200


def test_faiss_corruption_detection_and_rebuild_and_privacy_deletion(tmp_path) -> None:
    db_file = tmp_path / "phase12_test.db"
    engine = create_engine(f"sqlite:///{db_file}", connect_args={"check_same_thread": False})
    Base.metadata.create_all(bind=engine)
    TestingSession = sessionmaker(bind=engine, autocommit=False, autoflush=False, expire_on_commit=False)

    with TestingSession() as db:
        seed_catalog(db)

        # Build persisted FAISS index, corrupt metadata, and verify clean recovery from DB
        idx_dir = tmp_path / "faiss_store"
        mgr1 = RagIndexManager(index_dir=idx_dir)
        res1 = mgr1.ensure_index_ready(db)
        assert res1["faiss_available"] is True
        assert res1["indexed_chunks"] > 0

        (idx_dir / "metadata.json").write_text("{corrupt-json", encoding="utf-8")
        mgr2 = RagIndexManager(index_dir=idx_dir)
        assert mgr2.store.get_health_snapshot()["corrupted"] is True
        res2 = mgr2.verify_or_rebuild(db)
        assert res2["mode"] == "rebuild"
        assert res2["indexed_chunks"] == res1["indexed_chunks"]
        assert mgr2.store.get_health_snapshot()["corrupted"] is False

    # Test privacy summary, account deletion, user isolation, and API latency
    test_app = create_application()

    def override_get_db():
        with TestingSession() as s:
            yield s

    test_app.dependency_overrides[get_db] = override_get_db
    client = TestClient(test_app)

    r1 = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Privacy User One",
            "email": f"p1_{uuid.uuid4().hex[:6]}@example.com",
            "password": "Password123",
            "operating_mode": "blind_accessibility",
        },
    )
    assert r1.status_code == 201
    tok1 = r1.json()["access_token"]
    h1 = {"Authorization": f"Bearer {tok1}"}

    r2 = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Privacy User Two",
            "email": f"p2_{uuid.uuid4().hex[:6]}@example.com",
            "password": "Password123",
            "operating_mode": "regular_shopping",
        },
    )
    assert r2.status_code == 201
    tok2 = r2.json()["access_token"]
    h2 = {"Authorization": f"Bearer {tok2}"}

    summary = client.get("/api/v1/users/me/data-summary", headers=h1)
    assert summary.status_code == 200
    assert summary.json()["retention_policy_days"] >= 30

    # Wrong password rejected
    bad_del = client.request(
        "DELETE",
        "/api/v1/users/me",
        headers=h1,
        json={"password": "WrongPassword9", "confirm_deletion": True},
    )
    assert bad_del.status_code == 401

    # Valid account deletion purges user 1 while leaving user 2 intact
    ok_del = client.request(
        "DELETE",
        "/api/v1/users/me",
        headers=h1,
        json={"password": "Password123", "confirm_deletion": True},
    )
    assert ok_del.status_code == 200
    assert ok_del.json()["status"] == "deleted"
    assert client.get("/api/v1/auth/me", headers=h1).status_code == 401
    assert client.get("/api/v1/auth/me", headers=h2).status_code == 200

    # Performance baseline: 12 concurrent product search + health calls complete swiftly
    started = time.perf_counter()
    with ThreadPoolExecutor(max_workers=4) as pool:
        futs = [pool.submit(client.get, "/api/v1/products/search?q=chair") for _ in range(12)]
        statuses = [f.result().status_code for f in futs]
    elapsed_ms = (time.perf_counter() - started) * 1000.0
    assert all(code == 200 for code in statuses)
    assert elapsed_ms < 5000.0


def test_zero_cost_bootstrap_and_ephemeral_faiss_rebuild(tmp_path) -> None:
    from sqlalchemy import pool
    from app.database.bootstrap import seed_empty_database_if_needed

    engine = create_engine(
        "sqlite:///:memory:",
        connect_args={"check_same_thread": False},
        poolclass=pool.StaticPool,
    )
    Base.metadata.create_all(bind=engine)
    Session = sessionmaker(bind=engine)

    neon_settings = Settings(
        environment="production",
        jwt_secret_key="Z" * 40,
        database_url="postgresql://neonuser:pass@ep-demo-1234.us-east-2.aws.neon.tech/voicemart_ai?sslmode=require",
        db_pool_size=3,
        db_max_overflow=2,
        cors_origins=["https://akshayk2255.github.io"],
        auto_seed_empty_db=True,
        rebuild_faiss_on_start=True,
        faiss_index_dir=str(tmp_path / "ephemeral_faiss"),
    )
    assert neon_settings.database_url.startswith("postgresql+psycopg://")
    assert neon_settings.db_pool_size == 3

    with Session() as db:
        first_run = seed_empty_database_if_needed(db)
        assert first_run["seeded"] is True
        assert first_run["products_inserted"] == 45
        assert first_run["knowledge_inserted"] >= 1

        # Second run does not overwrite or duplicate existing data
        second_run = seed_empty_database_if_needed(db)
        assert second_run["seeded"] is False
        assert second_run["existing_products"] == 45

        # Ephemeral FAISS rebuilds cleanly from database when directory starts empty
        mgr = RagIndexManager(settings=neon_settings)
        res = mgr.ensure_index_ready(db)
        assert res["faiss_available"] is True
        assert res["indexed_chunks"] >= 50
