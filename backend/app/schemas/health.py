"""Pydantic schemas for health and system diagnostics."""

from typing import Any, Dict, Optional

from pydantic import BaseModel


class HealthResponse(BaseModel):
    """Public health payload (never exposes secrets or credentials)."""

    status: str
    app_name: str
    version: str
    environment: str
    database_connected: bool
    gemini_configured: bool = False
    faiss_index: Optional[Dict[str, Any]] = None
    metrics: Optional[Dict[str, Any]] = None
