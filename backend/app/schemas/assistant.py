"""Pydantic schemas for Gemini NLU extraction and authenticated Assistant Chat API."""

import uuid
from datetime import datetime
from decimal import Decimal
from typing import Any, Dict, List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.schemas.product import ProductRead

AssistantIntent = Literal[
    "shopping_request",
    "product_search",
    "recommendation_request",
    "explain_recommendation",
    "comparison_request",
    "price_history_inquiry",
    "availability_verification",
    "cheaper_alternatives",
    "replace_item",
    "budget_inquiry",
    "add_to_cart",
    "remove_from_cart",
    "update_cart_quantity",
    "view_cart",
    "cart_total",
    "checkout",
    "order_history",
    "order_status",
    "cancel_order",
    "clarification_needed",
    "general_help",
    "unsupported",
]


class ExtractedItemRequirement(BaseModel):
    """Validated product item requirement extracted from natural language."""

    query: str = Field(..., min_length=1, max_length=120)
    category: Optional[str] = Field(default=None, max_length=64)
    quantity: int = Field(default=1, ge=1, le=50)
    max_price: Optional[Decimal] = Field(
        default=None,
        ge=0,
        le=Decimal("10000000"),
    )
    brand: Optional[str] = Field(default=None, max_length=64)
    attributes: List[str] = Field(default_factory=list, max_length=10)
    in_stock_only: bool = False
    target_slot: Optional[str] = Field(default=None, max_length=64)

    @field_validator("query", mode="before")
    @classmethod
    def clean_query(cls, value: Any) -> str:
        text = str(value or "").strip()
        if not text:
            raise ValueError("Item query cannot be empty.")
        return text

    @field_validator("category", "brand", "target_slot", mode="before")
    @classmethod
    def clean_optional_str(cls, value: Any) -> Optional[str]:
        if value is None:
            return None
        text = str(value).strip()
        return text or None

    @field_validator("attributes", mode="before")
    @classmethod
    def clean_attributes(cls, value: Any) -> List[str]:
        if not isinstance(value, list):
            return []
        cleaned: List[str] = []
        for entry in value:
            text = str(entry or "").strip()
            if text and text not in cleaned:
                cleaned.append(text[:64])
        return cleaned[:10]


class GeminiExtractedRequirements(BaseModel):
    """Structured NLU output returned by Gemini and validated by FastAPI."""

    intent: AssistantIntent
    message: str = Field(..., min_length=1, max_length=1200)
    budget: Optional[Decimal] = Field(
        default=None,
        ge=0,
        le=Decimal("10000000"),
    )
    currency: str = Field(default="INR", min_length=3, max_length=3)
    preferred_brand: Optional[str] = Field(default=None, max_length=64)
    items: List[ExtractedItemRequirement] = Field(default_factory=list, max_length=12)
    availability_required: bool = False
    requires_clarification: bool = False
    clarification_question: Optional[str] = Field(default=None, max_length=500)

    @field_validator("message", mode="before")
    @classmethod
    def clean_message(cls, value: Any) -> str:
        text = str(value or "").strip()
        if not text:
            raise ValueError("Assistant message cannot be empty.")
        return text

    @field_validator("currency", mode="before")
    @classmethod
    def normalize_currency(cls, value: Any) -> str:
        text = str(value or "INR").strip().upper()
        if len(text) != 3 or not text.isalpha():
            return "INR"
        return text

    @field_validator("preferred_brand", "clarification_question", mode="before")
    @classmethod
    def clean_nullable_text(cls, value: Any) -> Optional[str]:
        if value is None:
            return None
        text = str(value).strip()
        return text or None


class AssistantChatRequest(BaseModel):
    """Request body for `POST /api/v1/assistant/chat`."""

    message: str = Field(..., min_length=1, max_length=2000)
    session_id: Optional[uuid.UUID] = None
    language: str = Field(default="en-IN", min_length=2, max_length=16)
    start_new_session: bool = False

    @field_validator("message", mode="before")
    @classmethod
    def validate_non_blank_message(cls, value: Any) -> str:
        text = str(value or "").strip()
        if not text:
            raise ValueError("Message must not be empty.")
        return text

    @field_validator("language", mode="before")
    @classmethod
    def validate_language(cls, value: Any) -> str:
        text = str(value or "en-IN").strip()
        return text or "en-IN"


class ConversationMessageRead(BaseModel):
    """Persisted turn inside an authenticated user's shopping conversation."""

    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    role: Literal["user", "assistant"]
    content: str
    language: str
    intent: Optional[str] = None
    created_at: datetime


class AssistantSessionMetadata(BaseModel):
    """Operational metadata returned with assistant responses."""

    model: str
    grounded_product_count: int = 0
    estimated_matched_total: Optional[Decimal] = None
    remaining_budget: Optional[Decimal] = None
    history_message_count: int = 0
    source: Literal["gemini", "deterministic_fallback"] = "gemini"
    ai_generated: bool = True
    fallback_reason: Optional[str] = None
    agent_trace: List[str] = Field(default_factory=list)
    budget_feasible: Optional[bool] = None
    comparison_summary: List[Dict[str, Any]] = Field(default_factory=list)
    recommendations: List[Dict[str, Any]] = Field(default_factory=list)
    explanations: List[Dict[str, Any]] = Field(default_factory=list)
    retrieval_source: Optional[str] = None
    cart_summary: Optional[Dict[str, Any]] = None
    order_data: Optional[Dict[str, Any]] = None
    orders: List[Dict[str, Any]] = Field(default_factory=list)
    suggested_route: Optional[str] = None


class AssistantChatResponse(BaseModel):
    """Validated response payload from `POST /api/v1/assistant/chat`."""

    session_id: uuid.UUID
    message: str
    intent: AssistantIntent
    requirements: GeminiExtractedRequirements
    requires_clarification: bool
    clarification_question: Optional[str] = None
    products: List[ProductRead] = Field(default_factory=list)
    metadata: AssistantSessionMetadata


class AssistantSessionRead(BaseModel):
    """Persisted shopping conversation session and recent bounded messages."""

    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    user_id: uuid.UUID
    status: str
    mode: str
    initial_prompt: Optional[str] = None
    total_budget: Optional[Decimal] = None
    currency: str
    active_requirements: Optional[Dict[str, Any]] = None
    messages: List[ConversationMessageRead] = Field(default_factory=list)
    created_at: datetime
    updated_at: datetime
