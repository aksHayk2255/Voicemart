"""Pydantic schemas for Category, Product, pagination, and admin operations."""

import uuid
from datetime import datetime
from decimal import Decimal
from typing import Any, Dict, List, Optional

from pydantic import BaseModel, ConfigDict, Field, model_validator


class CategoryBase(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    slug: str = Field(min_length=1, max_length=140)
    description: Optional[str] = None
    image_url: Optional[str] = Field(default=None, max_length=500)
    is_active: bool = True
    parent_id: Optional[uuid.UUID] = None


class CategoryCreate(CategoryBase):
    pass


class CategoryUpdate(BaseModel):
    name: Optional[str] = Field(default=None, min_length=1, max_length=120)
    slug: Optional[str] = Field(default=None, min_length=1, max_length=140)
    description: Optional[str] = None
    image_url: Optional[str] = Field(default=None, max_length=500)
    is_active: Optional[bool] = None
    parent_id: Optional[uuid.UUID] = None


class CategoryRead(CategoryBase):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    created_at: datetime
    updated_at: datetime


class CategorySummary(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    name: str
    slug: str


class ProductBase(BaseModel):
    sku: str = Field(min_length=1, max_length=64)
    name: str = Field(min_length=1, max_length=200)
    brand: Optional[str] = Field(default=None, max_length=120)
    description: str = Field(min_length=1)
    spoken_summary: Optional[str] = None
    price: Decimal = Field(ge=0)
    discount_price: Optional[Decimal] = Field(default=None, ge=0)
    currency: str = Field(default="INR", min_length=3, max_length=3)
    stock_quantity: int = Field(default=0, ge=0)
    image_url: Optional[str] = Field(default=None, max_length=500)
    rating: Optional[float] = Field(default=None, ge=0, le=5)
    review_count: int = Field(default=0, ge=0)
    is_featured: bool = False
    attributes: Optional[Dict[str, Any]] = None
    category_id: Optional[uuid.UUID] = None
    is_active: bool = True

    @model_validator(mode="after")
    def validate_discount_price(self) -> "ProductBase":
        if self.discount_price is not None and self.discount_price > self.price:
            raise ValueError("Discount price cannot exceed regular price.")
        return self


class ProductCreate(ProductBase):
    pass


class ProductUpdate(BaseModel):
    sku: Optional[str] = Field(default=None, min_length=1, max_length=64)
    name: Optional[str] = Field(default=None, min_length=1, max_length=200)
    brand: Optional[str] = Field(default=None, max_length=120)
    description: Optional[str] = Field(default=None, min_length=1)
    spoken_summary: Optional[str] = None
    price: Optional[Decimal] = Field(default=None, ge=0)
    discount_price: Optional[Decimal] = Field(default=None, ge=0)
    currency: Optional[str] = Field(default=None, min_length=3, max_length=3)
    stock_quantity: Optional[int] = Field(default=None, ge=0)
    image_url: Optional[str] = Field(default=None, max_length=500)
    rating: Optional[float] = Field(default=None, ge=0, le=5)
    review_count: Optional[int] = Field(default=None, ge=0)
    is_featured: Optional[bool] = None
    attributes: Optional[Dict[str, Any]] = None
    category_id: Optional[uuid.UUID] = None
    is_active: Optional[bool] = None


class StockUpdateRequest(BaseModel):
    stock_quantity: int = Field(ge=0)


class ProductRead(ProductBase):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    effective_price: Decimal
    is_available: bool
    availability_status: str
    category: Optional[CategorySummary] = None
    created_at: datetime
    updated_at: datetime


class ProductListResponse(BaseModel):
    items: List[ProductRead]
    total: int
    page: int
    page_size: int
    total_pages: int


class ProductDeleteResponse(BaseModel):
    message: str
    product: ProductRead
