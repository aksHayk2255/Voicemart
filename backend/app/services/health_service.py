"""Service layer for system health checks and observability snapshots."""

from app.core.config import Settings
from app.core.metrics import get_operational_metrics
from app.database.session import check_database_connection
from app.schemas.health import HealthResponse
from app.services.recommendation_service import get_shared_rag_service


def get_health_status(settings: Settings) -> HealthResponse:
    """Build public backend health status without exposing secrets."""
    db_ok = check_database_connection()
    try:
        faiss_info = get_shared_rag_service().retrieval_service.index_manager.store.get_health_snapshot()
    except Exception:
        faiss_info = {"faiss_available": False, "corrupted": False}

    return HealthResponse(
        status="ok",
        app_name=settings.app_name,
        version=settings.app_version,
        environment=settings.environment,
        database_connected=db_ok,
        gemini_configured=settings.is_gemini_configured,
        faiss_index=faiss_info,
        metrics=get_operational_metrics().snapshot(),
    )
