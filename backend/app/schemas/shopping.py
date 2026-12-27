"""Pydantic schemas for ShoppingSession, Order, and OrderItem."""

import uuid
from datetime import datetime
from decimal import Decimal
from typing import Any, Dict, List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field


class ShoppingSessionBase(BaseModel):
    status: Literal["active", "completed", "abandoned"] = "active"
    mode: Literal["blind_accessibility", "regular_shopping"] = "blind_accessibility"
    initial_prompt: Optional[str] = None
    total_budget: Optional[Decimal] = Field(default=None, ge=0)
    currency: str = Field(default="USD", min_length=3, max_length=3)
    plan_snapshot: Optional[Dict[str, Any]] = None


class ShoppingSessionRead(ShoppingSessionBase):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    user_id: uuid.UUID
    created_at: datetime
    updated_at: datetime


class CheckoutRequest(BaseModel):
    """Request body for `POST /api/v1/orders/checkout` (all prices derived on backend)."""

    delivery_address: str = Field(..., min_length=10, max_length=500)
    recipient_name: Optional[str] = Field(default=None, max_length=120)
    phone_number: Optional[str] = Field(default=None, max_length=32)
    payment_method: Literal["cash_on_delivery", "simulated_online_payment"]
    idempotency_key: Optional[str] = Field(default=None, min_length=4, max_length=128)
    simulate_payment_failure: bool = False
    notes: Optional[str] = Field(default=None, max_length=400)


class OrderCancelRequest(BaseModel):
    """Optional cancellation reason for `POST /api/v1/orders/{order_id}/cancel`."""

    reason: Optional[str] = Field(default=None, max_length=300)


class OrderItemRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    order_id: uuid.UUID
    product_id: uuid.UUID
    product_name_snapshot: Optional[str] = None
    quantity: int
    unit_price: Decimal
    line_total: Decimal
    subtotal: Decimal


class OrderRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    user_id: uuid.UUID
    order_number: str
    shopping_session_id: Optional[uuid.UUID] = None
    status: str
    order_status: str
    subtotal: Decimal
    discount: Decimal
    total_amount: Decimal
    currency: str
    payment_method: str
    payment_status: str
    shipping_address: Optional[str] = None
    delivery_address: Optional[str] = None
    recipient_name: Optional[str] = None
    phone_number: Optional[str] = None
    notes: Optional[str] = None
    items: List[OrderItemRead] = Field(default_factory=list)
    created_at: datetime
    updated_at: datetime
