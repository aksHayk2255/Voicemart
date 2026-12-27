"""Pydantic v2 schemas for Phase 11 product intelligence, variants, imports, price history, and comparisons."""

from datetime import datetime
from decimal import Decimal
from typing import Any, Dict, List, Optional
import uuid

from pydantic import BaseModel, ConfigDict, Field


class BrandCreate(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    description: Optional[str] = Field(default=None, max_length=1000)


class BrandRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    name: str
    slug: str
    description: Optional[str] = None
    is_active: bool
    created_at: datetime


class ProductVariantCreate(BaseModel):
    sku: str = Field(min_length=1, max_length=64)
    variant_name: str = Field(min_length=1, max_length=160)
    color: Optional[str] = Field(default=None, max_length=64)
    size: Optional[str] = Field(default=None, max_length=64)
    attributes: Dict[str, Any] = Field(default_factory=dict)
    price: Decimal = Field(ge=0)
    discount_price: Optional[Decimal] = Field(default=None, ge=0)
    stock_quantity: int = Field(default=0, ge=0)


class ProductVariantUpdate(BaseModel):
    variant_name: Optional[str] = Field(default=None, min_length=1, max_length=160)
    color: Optional[str] = Field(default=None, max_length=64)
    size: Optional[str] = Field(default=None, max_length=64)
    attributes: Optional[Dict[str, Any]] = None
    price: Optional[Decimal] = Field(default=None, ge=0)
    discount_price: Optional[Decimal] = Field(default=None, ge=0)
    stock_quantity: Optional[int] = Field(default=None, ge=0)
    is_active: Optional[bool] = None


class ProductVariantRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    product_id: uuid.UUID
    sku: str
    variant_name: str
    color: Optional[str] = None
    size: Optional[str] = None
    attributes: Optional[Dict[str, Any]] = None
    price: Decimal
    discount_price: Optional[Decimal] = None
    stock_quantity: int
    is_active: bool


class PriceObservationRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    price: Decimal
    previous_price: Optional[Decimal] = None
    discount_price: Optional[Decimal] = None
    currency: str
    stock_quantity: int
    availability_status: str
    source: str
    is_authorized_source: bool
    observed_at: datetime


class PriceFreshnessRead(BaseModel):
    status: str  # "fresh" | "stale" | "unverified"
    is_fresh: bool
    is_live_claim_allowed: bool
    age_minutes: Optional[int] = None
    ttl_minutes: int
    last_observed_at: Optional[datetime] = None
    source: Optional[str] = None
    notice: str


class ProductPriceHistoryResponse(BaseModel):
    product_id: uuid.UUID
    product_name: str
    current_price: Decimal
    effective_price: Decimal
    previous_price: Optional[Decimal] = None
    discount_amount: Optional[Decimal] = None
    price_change: Optional[Decimal] = None
    currency: str = "INR"
    availability_status: str
    freshness: PriceFreshnessRead
    observations: List[PriceObservationRead] = Field(default_factory=list)


class ReviewSummaryRead(BaseModel):
    product_id: uuid.UUID
    has_verified_reviews: bool
    data_status: str  # "verified_source" | "unavailable"
    average_rating: Optional[float] = None
    review_count: int = 0
    positive_themes: List[str] = Field(default_factory=list)
    negative_themes: List[str] = Field(default_factory=list)
    common_complaints: List[str] = Field(default_factory=list)
    verified_source: Optional[str] = None
    generated_summary: Optional[str] = None
    reviewed_at: Optional[datetime] = None
    notice: str


class ProductIntelligenceResponse(BaseModel):
    product_id: uuid.UUID
    sku: str
    name: str
    brand: Optional[str] = None
    category: Optional[str] = None
    price: Decimal
    effective_price: Decimal
    discount_price: Optional[Decimal] = None
    availability_status: str
    stock_quantity: int
    source_provenance: str
    specifications: Dict[str, Any] = Field(default_factory=dict)
    missing_specifications: List[str] = Field(default_factory=list)
    completeness_score: float = 0.0
    features: List[str] = Field(default_factory=list)
    known_limitations: List[str] = Field(default_factory=list)
    variants: List[ProductVariantRead] = Field(default_factory=list)
    freshness: PriceFreshnessRead
    review_summary: ReviewSummaryRead


class ProductCompareRequest(BaseModel):
    product_ids: List[uuid.UUID] = Field(min_length=2, max_length=5)
    budget: Optional[Decimal] = Field(default=None, gt=0)


class ProductCompareEntry(BaseModel):
    product_id: uuid.UUID
    sku: str
    name: str
    brand: Optional[str] = None
    category: Optional[str] = None
    price: Decimal
    effective_price: Decimal
    discount_savings: Decimal = Decimal("0.00")
    availability_status: str
    stock_quantity: int
    budget_fit: Optional[str] = None  # "within_budget" | "over_budget" | None
    specifications: Dict[str, str] = Field(default_factory=dict)
    missing_specifications: List[str] = Field(default_factory=list)
    features: List[str] = Field(default_factory=list)
    known_limitations: List[str] = Field(default_factory=list)
    freshness: PriceFreshnessRead
    verified_rating: Optional[float] = None
    verified_review_count: int = 0


class ProductComparisonMatrixResponse(BaseModel):
    compared_count: int
    budget: Optional[Decimal] = None
    currency: str = "INR"
    spec_keys: List[str] = Field(default_factory=list)
    entries: List[ProductCompareEntry] = Field(default_factory=list)
    best_value_product_id: Optional[uuid.UUID] = None
    summary: str


class CatalogJsonImportRequest(BaseModel):
    source_name: str = Field(default="admin_json_import", min_length=1, max_length=160)
    provider_key: str = Field(default="json_import", min_length=1, max_length=64)
    is_authorized_source: bool = True
    products: List[Dict[str, Any]] = Field(min_length=1)


class CatalogSourceRegisterRequest(BaseModel):
    provider_key: str = Field(min_length=1, max_length=64)
    name: str = Field(min_length=1, max_length=160)
    source_url: Optional[str] = Field(default=None, max_length=500)
    is_enabled: bool = True
    is_authorized: bool = True
    trust_level: str = Field(default="authorized_partner", max_length=32)


class CatalogSyncRequest(BaseModel):
    inline_payload: Optional[Dict[str, Any] | List[Dict[str, Any]]] = None


class CatalogImportJobRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    user_id: Optional[uuid.UUID] = None
    provider_key: str
    source_name: str
    status: str
    total_rows: int
    created_count: int
    updated_count: int
    skipped_duplicates: int
    failed_count: int
    error_report: Optional[List[Dict[str, Any]]] = None
    duplicate_candidates: Optional[List[Dict[str, Any]]] = None
    created_at: datetime


class CatalogSourceRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    provider_key: str
    name: str
    source_url: Optional[str] = None
    is_enabled: bool
    is_authorized: bool
    trust_level: str
    last_synced_at: Optional[datetime] = None


class RagSyncHealthRead(BaseModel):
    faiss_available: bool
    embedding_model: str
    indexed_chunks: int
    indexed_documents: int
    authoritative_documents: int
    active_products: int
    pending_updates: int
    obsolete_documents: int
    in_sync: bool


class CatalogSyncStatusResponse(BaseModel):
    providers: List[Dict[str, str | bool]]
    sources: List[CatalogSourceRead]
    rag_health: RagSyncHealthRead


class DuplicateCandidateReportResponse(BaseModel):
    total_jobs_with_candidates: int
    candidates: List[Dict[str, Any]] = Field(default_factory=list)


class DataQualityReportResponse(BaseModel):
    total_active_products: int
    average_completeness: float
    items_missing_specs: int
    items: List[Dict[str, Any]] = Field(default_factory=list)


class AdminAuditLogRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    user_id: Optional[uuid.UUID] = None
    action: str
    resource_type: str
    resource_id: Optional[str] = None
    details: Optional[Dict[str, Any]] = None
    created_at: datetime
