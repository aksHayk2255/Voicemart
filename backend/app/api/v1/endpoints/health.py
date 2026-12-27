"""Health check and readiness API endpoints."""

from fastapi import APIRouter, Depends, status
from fastapi.responses import JSONResponse

from app.core.config import Settings, get_settings
from app.schemas.health import HealthResponse
from app.services.health_service import get_health_status

router = APIRouter(tags=["Health"])


@router.get("/health", response_model=HealthResponse, summary="Backend Health Check")
async def health_check(settings: Settings = Depends(get_settings)) -> HealthResponse:
    """Return backend availability, application version, DB connectivity, and FAISS/metrics status."""
    return get_health_status(settings)


@router.get("/health/ready", response_model=HealthResponse, summary="Production Readiness Probe")
async def readiness_check(settings: Settings = Depends(get_settings)):
    """Return HTTP 200 when PostgreSQL is reachable or HTTP 503 when database is down."""
    payload = get_health_status(settings)
    if not payload.database_connected:
        return JSONResponse(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            content=payload.model_dump(mode="json"),
        )
    return payload
