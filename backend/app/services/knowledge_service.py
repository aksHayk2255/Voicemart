"""Administrative CRUD for verified ProductKnowledgeDocument entries & FAISS sync."""

from typing import List, Optional
import uuid

from fastapi import status
from sqlalchemy import desc, select
from sqlalchemy.orm import Session

from app.core.exceptions import AppException
from app.models.knowledge import ProductKnowledgeDocument
from app.rag.document_loader import sanitize_untrusted_text
from app.rag.index_manager import RagIndexManager
from app.schemas.recommendation import (
    KnowledgeDocumentCreate,
    KnowledgeDocumentRead,
    KnowledgeDocumentUpdate,
)


def list_knowledge_documents(
    db: Session,
    *,
    product_id: Optional[uuid.UUID] = None,
    category_id: Optional[uuid.UUID] = None,
    active_only: bool = True,
) -> List[KnowledgeDocumentRead]:
    stmt = select(ProductKnowledgeDocument).order_by(
        desc(ProductKnowledgeDocument.updated_at)
    )
    if active_only:
        stmt = stmt.where(ProductKnowledgeDocument.is_active.is_(True))
    if product_id is not None:
        stmt = stmt.where(ProductKnowledgeDocument.product_id == product_id)
    if category_id is not None:
        stmt = stmt.where(ProductKnowledgeDocument.category_id == category_id)
    rows = db.scalars(stmt).all()
    return [KnowledgeDocumentRead.model_validate(row) for row in rows]


def create_knowledge_document(
    db: Session,
    *,
    payload: KnowledgeDocumentCreate,
    index_manager: Optional[RagIndexManager] = None,
) -> KnowledgeDocumentRead:
    doc = ProductKnowledgeDocument(
        title=sanitize_untrusted_text(payload.title),
        content=sanitize_untrusted_text(payload.content),
        category_id=payload.category_id,
        product_id=payload.product_id,
        source=sanitize_untrusted_text(payload.source),
        source_type=payload.source_type,
        use_cases=[sanitize_untrusted_text(x) for x in payload.use_cases if x.strip()],
        advantages=[sanitize_untrusted_text(x) for x in payload.advantages if x.strip()],
        limitations=[sanitize_untrusted_text(x) for x in payload.limitations if x.strip()],
        version=1,
        is_active=True,
    )
    db.add(doc)
    db.commit()
    db.refresh(doc)
    if index_manager is not None:
        index_manager.ensure_index_ready(db)
    return KnowledgeDocumentRead.model_validate(doc)


def update_knowledge_document(
    db: Session,
    *,
    doc_id: uuid.UUID,
    payload: KnowledgeDocumentUpdate,
    index_manager: Optional[RagIndexManager] = None,
) -> KnowledgeDocumentRead:
    doc = db.scalar(
        select(ProductKnowledgeDocument).where(ProductKnowledgeDocument.id == doc_id)
    )
    if doc is None:
        raise AppException(
            message="Knowledge document not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="knowledge_doc_not_found",
        )

    if payload.title is not None:
        doc.title = sanitize_untrusted_text(payload.title)
    if payload.content is not None:
        doc.content = sanitize_untrusted_text(payload.content)
    if "category_id" in payload.model_fields_set:
        doc.category_id = payload.category_id
    if "product_id" in payload.model_fields_set:
        doc.product_id = payload.product_id
    if payload.source is not None:
        doc.source = sanitize_untrusted_text(payload.source)
    if payload.source_type is not None:
        doc.source_type = payload.source_type
    if payload.use_cases is not None:
        doc.use_cases = [sanitize_untrusted_text(x) for x in payload.use_cases if x.strip()]
    if payload.advantages is not None:
        doc.advantages = [sanitize_untrusted_text(x) for x in payload.advantages if x.strip()]
    if payload.limitations is not None:
        doc.limitations = [sanitize_untrusted_text(x) for x in payload.limitations if x.strip()]
    if payload.is_active is not None:
        doc.is_active = payload.is_active

    doc.version = int(doc.version or 1) + 1
    db.commit()
    db.refresh(doc)
    if index_manager is not None:
        index_manager.ensure_index_ready(db)
    return KnowledgeDocumentRead.model_validate(doc)


def deactivate_knowledge_document(
    db: Session,
    *,
    doc_id: uuid.UUID,
    index_manager: Optional[RagIndexManager] = None,
) -> KnowledgeDocumentRead:
    doc = db.scalar(
        select(ProductKnowledgeDocument).where(ProductKnowledgeDocument.id == doc_id)
    )
    if doc is None:
        raise AppException(
            message="Knowledge document not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="knowledge_doc_not_found",
        )
    doc.is_active = False
    doc.version = int(doc.version or 1) + 1
    db.commit()
    db.refresh(doc)
    if index_manager is not None:
        index_manager.remove_product_or_knowledge(f"knowledge:{doc.id}")
    return KnowledgeDocumentRead.model_validate(doc)
