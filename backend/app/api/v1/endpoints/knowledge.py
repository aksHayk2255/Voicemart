"""Product knowledge base & FAISS index management endpoints."""

from typing import List, Optional
import uuid

from fastapi import APIRouter, BackgroundTasks, Depends, Query, status
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, get_rag_service, require_admin
from app.database.session import SessionLocal, get_db
from app.models.user import User
from app.rag.rag_service import RagService
from app.schemas.recommendation import (
    KnowledgeDocumentCreate,
    KnowledgeDocumentRead,
    KnowledgeDocumentUpdate,
    RagIndexStatusResponse,
)
from app.services import knowledge_service

router = APIRouter(prefix="/knowledge", tags=["Knowledge Base"])


def _background_sync_index(rag_service: RagService) -> None:
    with SessionLocal() as bg_db:
        rag_service.retrieval_service.index_manager.ensure_index_ready(bg_db)


@router.get(
    "",
    response_model=List[KnowledgeDocumentRead],
    summary="List active verified product knowledge documents",
)
def list_knowledge_docs(
    product_id: Optional[uuid.UUID] = Query(default=None),
    category_id: Optional[uuid.UUID] = Query(default=None),
    _user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[KnowledgeDocumentRead]:
    return knowledge_service.list_knowledge_documents(
        db,
        product_id=product_id,
        category_id=category_id,
    )


@router.post(
    "",
    response_model=KnowledgeDocumentRead,
    status_code=status.HTTP_201_CREATED,
    summary="Create a verified product knowledge document (Admin only)",
)
def create_knowledge_doc(
    payload: KnowledgeDocumentCreate,
    _admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
    rag_service: RagService = Depends(get_rag_service),
) -> KnowledgeDocumentRead:
    return knowledge_service.create_knowledge_document(
        db,
        payload=payload,
        index_manager=rag_service.retrieval_service.index_manager,
    )


@router.put(
    "/{doc_id}",
    response_model=KnowledgeDocumentRead,
    summary="Update a product knowledge document and increment version (Admin only)",
)
def update_knowledge_doc(
    doc_id: uuid.UUID,
    payload: KnowledgeDocumentUpdate,
    _admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
    rag_service: RagService = Depends(get_rag_service),
) -> KnowledgeDocumentRead:
    return knowledge_service.update_knowledge_document(
        db,
        doc_id=doc_id,
        payload=payload,
        index_manager=rag_service.retrieval_service.index_manager,
    )


@router.delete(
    "/{doc_id}",
    response_model=KnowledgeDocumentRead,
    summary="Soft-deactivate a product knowledge document and prune FAISS (Admin only)",
)
def delete_knowledge_doc(
    doc_id: uuid.UUID,
    _admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
    rag_service: RagService = Depends(get_rag_service),
) -> KnowledgeDocumentRead:
    return knowledge_service.deactivate_knowledge_document(
        db,
        doc_id=doc_id,
        index_manager=rag_service.retrieval_service.index_manager,
    )


@router.post(
    "/rebuild-index",
    response_model=RagIndexStatusResponse,
    summary="Rebuild FAISS vector index from PostgreSQL catalog & knowledge docs (Admin only)",
)
def rebuild_faiss_index(
    background: bool = Query(default=False),
    background_tasks: BackgroundTasks = BackgroundTasks(),
    _admin: User = Depends(require_admin),
    db: Session = Depends(get_db),
    rag_service: RagService = Depends(get_rag_service),
) -> RagIndexStatusResponse:
    mgr = rag_service.retrieval_service.index_manager
    if background:
        background_tasks.add_task(_background_sync_index, rag_service)
        return RagIndexStatusResponse(
            faiss_available=mgr.store.is_available,
            indexed_chunks=mgr.store.count,
            added=0,
            removed=0,
            mode="scheduled_background",
        )
    result = mgr.rebuild_index(db)
    return RagIndexStatusResponse(**result)
