"""Pydantic schemas for persistent ShoppingCart and CartItem APIs."""

import uuid
from datetime import datetime
from decimal import Decimal
from typing import List, Optional

from pydantic import BaseModel, ConfigDict, Field

from app.schemas.product import ProductRead


class CartItemAddRequest(BaseModel):
    """Request body for `POST /api/v1/cart/items` (never accepts client prices)."""

    product_id: uuid.UUID
    quantity: int = Field(default=1, ge=1, le=50)


class CartItemUpdateRequest(BaseModel):
    """Request body for `PUT /api/v1/cart/items/{item_id}`."""

    quantity: int = Field(..., ge=1, le=50)


class CartItemRead(BaseModel):
    """Validated shopping cart line item with current database pricing."""

    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    cart_id: uuid.UUID
    product_id: uuid.UUID
    quantity: int
    unit_price: Decimal
    line_total: Decimal
    product: Optional[ProductRead] = None
    created_at: datetime
    updated_at: datetime


class CartSummaryRead(BaseModel):
    """Authoritative backend-computed totals for the active cart."""

    cart_id: Optional[uuid.UUID] = None
    item_count: int = 0
    distinct_items: int = 0
    subtotal: Decimal = Decimal("0.00")
    discount: Decimal = Decimal("0.00")
    total_amount: Decimal = Decimal("0.00")
    currency: str = "INR"
    unavailable_items: List[str] = Field(default_factory=list)


class CartRead(BaseModel):
    """Active user cart with items and authoritative totals."""

    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    user_id: uuid.UUID
    status: str
    items: List[CartItemRead] = Field(default_factory=list)
    summary: CartSummaryRead
    created_at: datetime
    updated_at: datetime
