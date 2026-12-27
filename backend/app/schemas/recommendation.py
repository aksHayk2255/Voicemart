"""Pydantic schemas for Phase 10 RAG knowledge base, personalization, and recommendations."""

from datetime import datetime
from decimal import Decimal
from typing import Any, Dict, List, Literal, Optional
import uuid

from pydantic import BaseModel, ConfigDict, Field

from app.schemas.product import ProductRead

KnowledgeSourceType = Literal[
    "verified_catalog",
    "manufacturer_spec",
    "accessibility_guide",
    "curated_editorial",
]
ConfidenceLevel = Literal["high", "medium", "low"]


class RecommendationContextualSignals(BaseModel):
    """Read-only shopping context derived from user's own order history & browsing."""

    previously_viewed_categories: List[str] = Field(default_factory=list)
    purchased_categories: List[str] = Field(default_factory=list)
    frequently_purchased_product_ids: List[uuid.UUID] = Field(default_factory=list)
    observed_average_order_total: Optional[Decimal] = None


class RecommendationPreferencesRead(BaseModel):
    """User-isolated recommendation preferences separating explicit settings from order context."""

    model_config = ConfigDict(from_attributes=True)

    user_id: uuid.UUID
    preferred_categories: List[str] = Field(default_factory=list)
    preferred_brands: List[str] = Field(default_factory=list)
    typical_budget: Optional[Decimal] = Field(default=None, ge=0)
    min_price_preference: Optional[Decimal] = Field(default=None, ge=0)
    max_price_preference: Optional[Decimal] = Field(default=None, ge=0)
    explicit_preferences: Dict[str, Any] = Field(default_factory=dict)
    personalization_enabled: bool = True
    contextual_signals: RecommendationContextualSignals = Field(
        default_factory=RecommendationContextualSignals
    )
    updated_at: Optional[datetime] = None


class RecommendationPreferencesUpdate(BaseModel):
    """Validated update payload for explicit non-sensitive shopping preferences."""

    preferred_categories: Optional[List[str]] = Field(default=None, max_length=15)
    preferred_brands: Optional[List[str]] = Field(default=None, max_length=20)
    typical_budget: Optional[Decimal] = Field(default=None, ge=0)
    min_price_preference: Optional[Decimal] = Field(default=None, ge=0)
    max_price_preference: Optional[Decimal] = Field(default=None, ge=0)
    explicit_preferences: Optional[Dict[str, Any]] = None
    personalization_enabled: Optional[bool] = None


class RecommendationSourceCitation(BaseModel):
    """Provenance record distinguishing DB catalog facts from curated knowledge."""

    title: str
    source: str
    source_type: KnowledgeSourceType
    snippet: str


class RecommendedProductRead(BaseModel):
    """Explainable recommendation grounded strictly in PostgreSQL & verified knowledge."""

    product: ProductRead
    product_id: uuid.UUID
    product_name: str
    current_price: Decimal
    availability: str
    relevant_specifications: Dict[str, str] = Field(default_factory=dict)
    missing_specifications: List[str] = Field(default_factory=list)
    match_reason: str
    known_limitations: List[str] = Field(default_factory=list)
    alternatives: List[ProductRead] = Field(default_factory=list)
    sources: List[RecommendationSourceCitation] = Field(default_factory=list)
    confidence: ConfidenceLevel = "medium"
    similarity_score: float = 0.0
    personalization_applied: bool = False


class RecommendationSearchRequest(BaseModel):
    """Request body for semantic RAG product recommendations."""

    query: str = Field(..., min_length=2, max_length=500)
    category_id: Optional[uuid.UUID] = None
    category_name: Optional[str] = Field(default=None, max_length=120)
    budget: Optional[Decimal] = Field(default=None, ge=0)
    brand: Optional[str] = Field(default=None, max_length=120)
    in_stock_only: bool = False
    limit: int = Field(default=5, ge=1, le=20)
    use_personalization: bool = True


class RecommendationListResponse(BaseModel):
    """Grounded recommendation feed or search result with explanation & notices."""

    query: Optional[str] = None
    items: List[RecommendedProductRead] = Field(default_factory=list)
    alternatives: List[ProductRead] = Field(default_factory=list)
    general_notices: List[str] = Field(default_factory=list)
    retrieval_source: Literal["faiss", "postgres_fallback", "preference_ranking"] = "faiss"
    explanation: str
    explanation_source: Literal["gemini", "deterministic_grounded"] = "deterministic_grounded"
    personalization_used: bool = False
    total: int = 0


class ProductExplanationResponse(BaseModel):
    """Detailed grounded explanation of why a product fits or where specs are missing."""

    product: ProductRead
    product_id: uuid.UUID
    product_name: str
    current_price: Decimal
    availability: str
    summary: str
    why_recommended: str
    relevant_specifications: Dict[str, str] = Field(default_factory=dict)
    missing_specifications: List[str] = Field(default_factory=list)
    known_limitations: List[str] = Field(default_factory=list)
    sources: List[RecommendationSourceCitation] = Field(default_factory=list)
    alternatives: List[ProductRead] = Field(default_factory=list)
    confidence: ConfidenceLevel = "medium"
    explanation_source: Literal["gemini", "deterministic_grounded"] = "deterministic_grounded"


class SimilarProductsResponse(BaseModel):
    """Vector-similar database products for a reference catalog item."""

    source_product_id: uuid.UUID
    items: List[ProductRead] = Field(default_factory=list)
    retrieval_source: Literal["faiss", "postgres_fallback"] = "faiss"


class KnowledgeDocumentCreate(BaseModel):
    """Admin request to add a traceable product knowledge document."""

    title: str = Field(..., min_length=3, max_length=255)
    content: str = Field(..., min_length=10, max_length=6000)
    category_id: Optional[uuid.UUID] = None
    product_id: Optional[uuid.UUID] = None
    source: str = Field(..., min_length=2, max_length=255)
    source_type: KnowledgeSourceType = "accessibility_guide"
    use_cases: List[str] = Field(default_factory=list, max_length=12)
    advantages: List[str] = Field(default_factory=list, max_length=12)
    limitations: List[str] = Field(default_factory=list, max_length=12)


class KnowledgeDocumentUpdate(BaseModel):
    """Admin update payload incrementing document version cleanly."""

    title: Optional[str] = Field(default=None, min_length=3, max_length=255)
    content: Optional[str] = Field(default=None, min_length=10, max_length=6000)
    category_id: Optional[uuid.UUID] = None
    product_id: Optional[uuid.UUID] = None
    source: Optional[str] = Field(default=None, min_length=2, max_length=255)
    source_type: Optional[KnowledgeSourceType] = None
    use_cases: Optional[List[str]] = None
    advantages: Optional[List[str]] = None
    limitations: Optional[List[str]] = None
    is_active: Optional[bool] = None


class KnowledgeDocumentRead(BaseModel):
    """Serialized knowledge document returned from API."""

    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    title: str
    content: str
    category_id: Optional[uuid.UUID] = None
    product_id: Optional[uuid.UUID] = None
    source: str
    source_type: str
    use_cases: List[str] = Field(default_factory=list)
    advantages: List[str] = Field(default_factory=list)
    limitations: List[str] = Field(default_factory=list)
    version: int
    is_active: bool
    created_at: datetime
    updated_at: datetime


class RagIndexStatusResponse(BaseModel):
    """Status report for FAISS vector index synchronization/rebuild."""

    faiss_available: bool
    indexed_chunks: int
    added: int
    removed: int
    mode: str
