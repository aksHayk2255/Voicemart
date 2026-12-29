"""FastAPI application entry point for VoiceMart AI."""

import logging
import time
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from typing import AsyncIterator

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles

from app.api.v1.router import api_router
from app.core.config import get_settings
from app.core.exceptions import register_exception_handlers
from app.core.logging import configure_logging
from app.core.metrics import get_operational_metrics
from app.core.rate_limit import SlidingWindowRateLimiter, classify_rate_limit_bucket
from app.database.bootstrap import seed_empty_database_if_needed
from app.database.session import SessionLocal, engine
from app.services.recommendation_service import get_shared_rag_service

logger = logging.getLogger(__name__)
_rate_limiter = SlidingWindowRateLimiter(window_seconds=60)


def get_rate_limiter() -> SlidingWindowRateLimiter:
    """Return global rate limiter instance (useful in tests and operational diagnostics)."""
    return _rate_limiter


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    """Application startup and graceful shutdown lifecycle hooks."""
    settings = get_settings()
    logger.info(
        "Starting %s v%s in %s mode",
        settings.app_name,
        settings.app_version,
        settings.environment,
    )
    if settings.auto_seed_empty_db or settings.rebuild_faiss_on_start:
        try:
            with SessionLocal() as db:
                if settings.auto_seed_empty_db:
                    seed_empty_database_if_needed(db)
                if settings.rebuild_faiss_on_start:
                    rag_summary = (
                        get_shared_rag_service()
                        .retrieval_service.index_manager.ensure_index_ready(db)
                    )
                    logger.info("startup_faiss_ready summary=%s", rag_summary)
        except Exception as exc:
            logger.warning("startup_bootstrap_skipped error=%s", exc)
    try:
        yield
    finally:
        engine.dispose()
        logger.info("Shutting down %s gracefully", settings.app_name)


def create_application() -> FastAPI:
    """Create and configure the FastAPI application instance."""
    settings = get_settings()
    configure_logging(settings.log_level)
    docs_enabled = (not settings.is_production) or settings.expose_docs_in_production

    app = FastAPI(
        title=settings.app_name,
        version=settings.app_version,
        description=(
            "VoiceMart AI backend API foundation for accessible, "
            "voice-first shopping."
        ),
        openapi_url=f"{settings.api_v1_prefix}/openapi.json" if docs_enabled else None,
        docs_url=f"{settings.api_v1_prefix}/docs" if docs_enabled else None,
        redoc_url=f"{settings.api_v1_prefix}/redoc" if docs_enabled else None,
        lifespan=lifespan,
    )

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "Idempotency-Key", "X-Request-ID"],
    )

    @app.middleware("http")
    async def observability_security_and_rate_limit_middleware(request: Request, call_next):
        cfg = get_settings()
        req_id = request.headers.get("X-Request-ID") or f"req_{uuid.uuid4().hex[:12]}"
        request.state.request_id = req_id
        started = time.perf_counter()

        if cfg.rate_limit_enabled:
            bucket = classify_rate_limit_bucket(request.url.path, cfg.api_v1_prefix)
            if bucket is not None:
                limits = {
                    "login": cfg.rate_limit_login_per_minute,
                    "register": cfg.rate_limit_register_per_minute,
                    "assistant": cfg.rate_limit_assistant_per_minute,
                    "catalog_import": cfg.rate_limit_catalog_import_per_minute,
                    "checkout": cfg.rate_limit_checkout_per_minute,
                }
                client_host = request.client.host if request.client else "unknown"
                allowed, retry_after = _rate_limiter.check(bucket, client_host, limits[bucket])
                if not allowed:
                    logger.warning(
                        "rate_limit_exceeded bucket=%s path=%s",
                        bucket,
                        request.url.path,
                        extra={
                            "request_id": req_id,
                            "method": request.method,
                            "path": request.url.path,
                            "status_code": 429,
                        },
                    )
                    return JSONResponse(
                        status_code=429,
                        headers={"Retry-After": str(retry_after), "X-Request-ID": req_id},
                        content={
                            "error": {
                                "code": "rate_limit_exceeded",
                                "message": "Too many requests. Please wait before retrying.",
                            }
                        },
                    )

        response = await call_next(request)
        duration_ms = round((time.perf_counter() - started) * 1000.0, 2)
        get_operational_metrics().record_request(
            status_code=response.status_code,
            duration_ms=duration_ms,
        )

        response.headers["X-Request-ID"] = req_id
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "strict-origin-when-cross-origin"
        if any(
            seg in request.url.path
            for seg in ("/auth/", "/orders/checkout", "/users/me")
        ):
            response.headers["Cache-Control"] = "no-store"

        logger.info(
            "%s %s -> %s (%.2fms)",
            request.method,
            request.url.path,
            response.status_code,
            duration_ms,
            extra={
                "request_id": req_id,
                "method": request.method,
                "path": request.url.path,
                "status_code": response.status_code,
                "duration_ms": duration_ms,
            },
        )
        return response

    register_exception_handlers(app)
    static_dir = Path(__file__).resolve().parent.parent / "static"
    static_dir.mkdir(parents=True, exist_ok=True)
    app.mount("/static", StaticFiles(directory=str(static_dir)), name="static")
    app.include_router(api_router, prefix=settings.api_v1_prefix)

    return app


app = create_application()
