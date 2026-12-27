"""External feed synchronization and incremental RAG/FAISS index health reporting."""

from datetime import datetime, timezone
import hashlib
import logging
from typing import Any, Dict, List, Optional

import httpx
from fastapi import status
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.config import Settings, get_settings
from app.core.exceptions import AppException
from app.integrations.catalog.import_service import import_catalog_records
from app.integrations.catalog.provider_registry import get_catalog_provider_registry
from app.models.catalog_intelligence import (
    AdminAuditLog,
    CatalogImportJob,
    ExternalCatalogSource,
)
from app.models.product import Product
from app.models.user import User
from app.rag.document_loader import load_all_rag_documents
from app.rag.index_manager import RagIndexManager

logger = logging.getLogger("app.integrations.catalog.sync_service")


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _doc_digest(doc: Any) -> str:
    payload = f"{doc.doc_id}:{doc.version}:{doc.title}:{doc.text}:{doc.source}"
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:20]


def list_catalog_sources(db: Session) -> List[ExternalCatalogSource]:
    return list(
        db.execute(
            select(ExternalCatalogSource).order_by(ExternalCatalogSource.provider_key.asc())
        ).scalars().all()
    )


def register_or_update_source(
    db: Session,
    *,
    provider_key: str,
    name: str,
    source_url: Optional[str] = None,
    is_enabled: bool = True,
    is_authorized: bool = True,
    trust_level: str = "authorized_partner",
) -> ExternalCatalogSource:
    get_catalog_provider_registry().get(provider_key)
    existing = db.execute(
        select(ExternalCatalogSource).where(ExternalCatalogSource.provider_key == provider_key)
    ).scalar_one_or_none()
    if existing is None:
        existing = ExternalCatalogSource(
            provider_key=provider_key,
            name=name,
            source_url=source_url,
            is_enabled=is_enabled,
            is_authorized=is_authorized,
            trust_level=trust_level,
        )
        db.add(existing)
    else:
        existing.name = name
        existing.source_url = source_url
        existing.is_enabled = is_enabled
        existing.is_authorized = is_authorized
        existing.trust_level = trust_level
    db.commit()
    db.refresh(existing)
    return existing


def sync_external_source(
    db: Session,
    *,
    user: User,
    provider_key: str,
    inline_payload: Optional[Dict[str, Any] | List[Dict[str, Any]]] = None,
    settings: Optional[Settings] = None,
    index_manager: Optional[RagIndexManager] = None,
) -> CatalogImportJob:
    """Sync from an authorized external source (inline payload or explicitly configured endpoint)."""
    cfg = settings or get_settings()
    key = provider_key.strip().lower()
    get_catalog_provider_registry().get(key)

    source_row = db.execute(
        select(ExternalCatalogSource).where(ExternalCatalogSource.provider_key == key)
    ).scalar_one_or_none()

    if inline_payload is None:
        if not cfg.catalog_external_sync_enabled:
            raise AppException(
                message="External HTTP catalog sync is disabled in backend configuration.",
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                error_code="external_catalog_sync_disabled",
            )
        target_url = (source_row.source_url if source_row and source_row.source_url else cfg.catalog_feed_url).strip()
        if not target_url:
            raise AppException(
                message="No authorized catalog feed URL is configured.",
                status_code=status.HTTP_400_BAD_REQUEST,
                error_code="missing_catalog_feed_url",
            )
        if source_row is not None and not source_row.is_authorized:
            raise AppException(
                message=f"Catalog source '{key}' is not marked as authorized.",
                status_code=status.HTTP_403_FORBIDDEN,
                error_code="unauthorized_catalog_source",
            )
        try:
            with httpx.Client(timeout=cfg.catalog_feed_timeout_seconds) as client:
                resp = client.get(target_url)
                resp.raise_for_status()
                raw_payload: Any = resp.json()
        except httpx.HTTPError as exc:
            raise AppException(
                message=f"External catalog feed request failed: {exc}",
                status_code=status.HTTP_502_BAD_GATEWAY,
                error_code="external_catalog_feed_error",
            ) from exc
        source_name = target_url
        is_authorized = source_row.is_authorized if source_row else True
    else:
        raw_payload = inline_payload
        source_name = source_row.name if source_row else f"{key}_authorized_sync"
        is_authorized = source_row.is_authorized if source_row else True

    job = import_catalog_records(
        db,
        user=user,
        provider_key=key,
        raw_payload=raw_payload,
        source_name=source_name,
        is_authorized_source=is_authorized,
        index_manager=index_manager,
    )

    if source_row is not None:
        source_row.last_synced_at = _utcnow()
        db.add(
            AdminAuditLog(
                user_id=user.id,
                action="external_catalog_sync",
                resource_type="external_catalog_source",
                resource_id=key,
                details={"job_id": str(job.id), "status": job.status},
            )
        )
        db.commit()

    return job


def get_rag_sync_health(
    db: Session,
    *,
    index_manager: RagIndexManager,
) -> Dict[str, Any]:
    """Inspect FAISS index vs PostgreSQL hashes to report stale/out-of-sync document counts."""
    docs = load_all_rag_documents(db)
    stored_hashes = index_manager.store.doc_hashes if index_manager.store else {}
    current_hashes = {doc.doc_id: _doc_digest(doc) for doc in docs}

    pending_updates = sum(
        1 for doc_id, digest in current_hashes.items() if stored_hashes.get(doc_id) != digest
    )
    obsolete_docs = sum(1 for doc_id in stored_hashes if doc_id not in current_hashes)
    active_products = db.execute(
        select(func.count(Product.id)).where(Product.is_active.is_(True))
    ).scalar_one()

    return {
        "faiss_available": index_manager.store.is_available,
        "embedding_model": index_manager.embeddings.model_name,
        "indexed_chunks": index_manager.store.count,
        "indexed_documents": len(stored_hashes),
        "authoritative_documents": len(docs),
        "active_products": int(active_products or 0),
        "pending_updates": pending_updates,
        "obsolete_documents": obsolete_docs,
        "in_sync": (pending_updates == 0 and obsolete_docs == 0 and index_manager.store.count > 0),
    }
