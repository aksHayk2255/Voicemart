"""Base provider contract and validated canonical external product DTO."""

from abc import ABC, abstractmethod
from decimal import Decimal
from typing import Any, Dict, List, Optional

from pydantic import BaseModel, Field


class ExternalVariantRecord(BaseModel):
    sku: str = Field(min_length=1, max_length=64)
    variant_name: str = Field(min_length=1, max_length=160)
    color: Optional[str] = None
    size: Optional[str] = None
    price: Decimal = Field(ge=0)
    discount_price: Optional[Decimal] = Field(default=None, ge=0)
    stock_quantity: int = Field(default=0, ge=0)
    attributes: Dict[str, Any] = Field(default_factory=dict)


class VerifiedReviewPayload(BaseModel):
    average_rating: Optional[float] = Field(default=None, ge=0, le=5)
    review_count: int = Field(default=0, ge=0)
    positive_themes: List[str] = Field(default_factory=list)
    negative_themes: List[str] = Field(default_factory=list)
    common_complaints: List[str] = Field(default_factory=list)
    verified_source: str = Field(min_length=2, max_length=160)
    generated_summary: Optional[str] = None


class ExternalProductRecord(BaseModel):
    """Normalized, sanitized product record parsed by any catalog provider."""

    external_product_id: str = Field(min_length=1, max_length=120)
    sku: str = Field(min_length=1, max_length=64)
    name: str = Field(min_length=1, max_length=200)
    brand: Optional[str] = Field(default=None, max_length=120)
    category: str = Field(default="General", min_length=1, max_length=120)
    description: str = Field(min_length=1, max_length=4000)
    price: Decimal = Field(ge=0)
    discount_price: Optional[Decimal] = Field(default=None, ge=0)
    currency: str = Field(default="INR", min_length=3, max_length=3)
    stock_quantity: int = Field(default=0, ge=0)
    image_url: Optional[str] = Field(default=None, max_length=500)
    specifications: Dict[str, str] = Field(default_factory=dict)
    features: List[str] = Field(default_factory=list)
    variants: List[ExternalVariantRecord] = Field(default_factory=list)
    source_provenance: str = Field(min_length=2, max_length=255)
    review_data: Optional[VerifiedReviewPayload] = None


class ParsedFeedResult(BaseModel):
    """Result returned by provider parsing containing valid records and per-row errors."""

    records: List[ExternalProductRecord] = Field(default_factory=list)
    row_errors: List[Dict[str, Any]] = Field(default_factory=list)
    total_rows: int = 0


class BaseCatalogProvider(ABC):
    """Extensible provider interface for CSV, JSON, manufacturer, and authorized API feeds."""

    provider_key: str
    display_name: str
    is_authorized_by_default: bool = True

    @abstractmethod
    def parse_payload(
        self,
        raw_payload: bytes | str | Dict[str, Any] | List[Dict[str, Any]],
        *,
        source_name: str,
    ) -> ParsedFeedResult:
        """Validate, sanitize, and normalize an incoming catalog payload into ExternalProductRecords."""
