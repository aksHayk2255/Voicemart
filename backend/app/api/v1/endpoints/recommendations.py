"""Authenticated intelligent RAG & personalized product recommendation endpoints."""

from decimal import Decimal
from typing import Optional
import uuid

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, get_gemini_service, get_rag_service
from app.database.session import get_db
from app.models.user import User
from app.rag.rag_service import RagService
from app.schemas.recommendation import (
    ProductExplanationResponse,
    RecommendationListResponse,
    RecommendationSearchRequest,
)
from app.services import recommendation_service
from app.services.gemini_service import GeminiService

router = APIRouter(prefix="/recommendations", tags=["Recommendations"])


@router.get(
    "",
    response_model=RecommendationListResponse,
    summary="Get personalized AI & RAG product recommendations",
)
def get_personalized_recommendations_endpoint(
    limit: int = Query(default=6, ge=1, le=20),
    category_id: Optional[uuid.UUID] = Query(default=None),
    budget: Optional[Decimal] = Query(default=None, ge=0),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    rag_service: RagService = Depends(get_rag_service),
    gemini_service: GeminiService = Depends(get_gemini_service),
) -> RecommendationListResponse:
    """Return personalized, PostgreSQL-grounded recommendations for the signed-in user."""
    return recommendation_service.get_personalized_recommendations(
        db,
        user=current_user,
        limit=limit,
        category_id=category_id,
        budget=budget,
        rag_service=rag_service,
        gemini_service=gemini_service,
    )


@router.post(
    "/search",
    response_model=RecommendationListResponse,
    summary="Search recommendations using semantic RAG + FAISS + budget constraints",
)
def search_recommendations_endpoint(
    payload: RecommendationSearchRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    rag_service: RagService = Depends(get_rag_service),
    gemini_service: GeminiService = Depends(get_gemini_service),
) -> RecommendationListResponse:
    """Semantic vector search grounded in PostgreSQL stock/price and verified knowledge."""
    return recommendation_service.search_recommendations(
        db,
        user=current_user,
        payload=payload,
        rag_service=rag_service,
        gemini_service=gemini_service,
    )


@router.get(
    "/{product_id}/explanation",
    response_model=ProductExplanationResponse,
    summary="Explain why a catalog product is recommended and disclose spec gaps",
)
def get_product_explanation_endpoint(
    product_id: uuid.UUID,
    query: Optional[str] = Query(default=None, max_length=300),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    rag_service: RagService = Depends(get_rag_service),
    gemini_service: GeminiService = Depends(get_gemini_service),
) -> ProductExplanationResponse:
    """Explain recommendation reasoning, verified specs, missing info, and provenance."""
    return recommendation_service.explain_product_recommendation(
        db,
        user=current_user,
        product_id=product_id,
        query=query,
        rag_service=rag_service,
        gemini_service=gemini_service,
    )
