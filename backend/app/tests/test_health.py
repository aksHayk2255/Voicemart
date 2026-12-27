"""Tests for the FastAPI health endpoint and error handling."""

from fastapi.testclient import TestClient

from app.main import app


def test_health_endpoint_returns_status_and_version() -> None:
    client = TestClient(app)
    response = client.get("/api/v1/health")

    assert response.status_code == 200
    payload = response.json()
    assert payload["status"] == "ok"
    assert payload["app_name"] == "VoiceMart AI"
    assert payload["version"] == "0.1.0"
    assert "database_connected" in payload
    assert "jwt_secret_key" not in payload
    assert "gemini_api_key" not in payload
