"""Service layer for product catalog querying, search, and admin management."""

import math
import uuid
from decimal import Decimal
from typing import List, Literal, Optional

from fastapi import status
from sqlalchemy import asc, desc, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, selectinload

from app.core.exceptions import AppException
from app.models.product import Category, Product
from app.schemas.product import (
    CategoryCreate,
    CategoryRead,
    CategoryUpdate,
    ProductCreate,
    ProductDeleteResponse,
    ProductListResponse,
    ProductRead,
    ProductUpdate,
)

SortByField = Literal["price", "name", "created_at", "rating"]
SortOrder = Literal["asc", "desc"]


def _parse_uuid(raw_id: str, error_code: str, not_found_message: str) -> uuid.UUID:
    try:
        return uuid.UUID(raw_id)
    except ValueError as exc:
        raise AppException(
            message=not_found_message,
            status_code=status.HTTP_404_NOT_FOUND,
            error_code=error_code,
        ) from exc


def _normalize_search_tokens(raw_query: str) -> List[str]:
    tokens = [t.strip() for t in raw_query.split() if t.strip()]
    return tokens


def _apply_search_filter(stmt, search_query: str):
    tokens = _normalize_search_tokens(search_query)
    if not tokens:
        return stmt

    for token in tokens:
        variants = [token]
        if len(token) > 3 and token.lower().endswith("s") and not token.lower().endswith("ss"):
            variants.append(token[:-1])

        token_clauses = []
        for variant in variants:
            pattern = f"%{variant}%"
            token_clauses.extend(
                [
                    Product.name.ilike(pattern),
                    Product.brand.ilike(pattern),
                    Product.description.ilike(pattern),
                    Category.name.ilike(pattern),
                ]
            )
        stmt = stmt.where(or_(*token_clauses))
    return stmt


def list_categories(db: Session, include_inactive: bool = False) -> List[CategoryRead]:
    """Return product categories ordered alphabetically."""
    stmt = select(Category).order_by(asc(Category.name))
    if not include_inactive:
        stmt = stmt.where(Category.is_active.is_(True))
    categories = db.scalars(stmt).all()
    return [CategoryRead.model_validate(cat) for cat in categories]


def list_products(
    db: Session,
    *,
    page: int = 1,
    page_size: int = 20,
    category_id: Optional[str] = None,
    search: Optional[str] = None,
    brand: Optional[str] = None,
    min_price: Optional[Decimal] = None,
    max_price: Optional[Decimal] = None,
    sort_by: SortByField = "created_at",
    sort_order: SortOrder = "desc",
    in_stock: Optional[bool] = None,
    include_inactive: bool = False,
) -> ProductListResponse:
    """Query paginated products with filtering, search, and sorting."""
    if min_price is not None and max_price is not None and min_price > max_price:
        raise AppException(
            message="min_price cannot be greater than max_price.",
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT
            if hasattr(status, "HTTP_422_UNPROCESSABLE_CONTENT")
            else 422,
            error_code="invalid_price_range",
        )

    effective_price = func.coalesce(Product.discount_price, Product.price)

    base_stmt = (
        select(Product)
        .outerjoin(Category, Product.category_id == Category.id)
        .options(selectinload(Product.category))
    )

    if not include_inactive:
        base_stmt = base_stmt.where(Product.is_active.is_(True))

    if category_id is not None:
        cat_uuid = _parse_uuid(
            category_id,
            error_code="category_not_found",
            not_found_message="Category not found.",
        )
        cat_exists = db.scalar(select(Category.id).where(Category.id == cat_uuid))
        if cat_exists is None:
            raise AppException(
                message="Category not found.",
                status_code=status.HTTP_404_NOT_FOUND,
                error_code="category_not_found",
            )
        base_stmt = base_stmt.where(Product.category_id == cat_uuid)

    if search:
        base_stmt = _apply_search_filter(base_stmt, search)

    if brand:
        base_stmt = base_stmt.where(Product.brand.ilike(f"%{brand.strip()}%"))

    if min_price is not None:
        base_stmt = base_stmt.where(effective_price >= min_price)

    if max_price is not None:
        base_stmt = base_stmt.where(effective_price <= max_price)

    if in_stock is True:
        base_stmt = base_stmt.where(
            Product.is_active.is_(True), Product.stock_quantity > 0
        )
    elif in_stock is False:
        base_stmt = base_stmt.where(Product.stock_quantity == 0)

    count_stmt = select(func.count()).select_from(base_stmt.subquery())
    total = int(db.scalar(count_stmt) or 0)

    sort_col = switch_sort_column(sort_by, effective_price)
    order_fn = asc if sort_order == "asc" else desc
    ordered_stmt = (
        base_stmt.order_by(order_fn(sort_col), asc(Product.name))
        .offset((page - 1) * page_size)
        .limit(page_size)
    )

    items = db.scalars(ordered_stmt).all()
    total_pages = math.ceil(total / page_size) if total > 0 else 0

    return ProductListResponse(
        items=[ProductRead.model_validate(item) for item in items],
        total=total,
        page=page,
        page_size=page_size,
        total_pages=total_pages,
    )


def switch_sort_column(sort_by: SortByField, effective_price):
    if sort_by == "price":
        return effective_price
    if sort_by == "name":
        return Product.name
    if sort_by == "rating":
        return func.coalesce(Product.rating, 0.0)
    return Product.created_at


def get_product_by_id(
    db: Session,
    product_id: str,
    *,
    include_inactive: bool = False,
) -> ProductRead:
    """Return a single product by UUID or raise 404."""
    prod_uuid = _parse_uuid(
        product_id,
        error_code="product_not_found",
        not_found_message="Product not found.",
    )
    stmt = (
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.id == prod_uuid)
    )
    if not include_inactive:
        stmt = stmt.where(Product.is_active.is_(True))

    product = db.scalar(stmt)
    if product is None:
        raise AppException(
            message="Product not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="product_not_found",
        )
    return ProductRead.model_validate(product)


def list_featured_products(db: Session, limit: int = 8) -> List[ProductRead]:
    """Return active featured/in-stock products based on database flags."""
    stmt = (
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.is_active.is_(True), Product.stock_quantity > 0)
        .order_by(
            desc(Product.is_featured),
            desc(Product.created_at),
            asc(Product.name),
        )
        .limit(limit)
    )
    items = db.scalars(stmt).all()
    return [ProductRead.model_validate(item) for item in items]


# --- Admin Operations ---


def create_category(db: Session, payload: CategoryCreate) -> CategoryRead:
    category = Category(**payload.model_dump())
    try:
        db.add(category)
        db.commit()
        db.refresh(category)
    except IntegrityError as exc:
        db.rollback()
        raise AppException(
            message="A category with this name or slug already exists.",
            status_code=status.HTTP_409_CONFLICT,
            error_code="category_conflict",
        ) from exc
    return CategoryRead.model_validate(category)


def update_category(
    db: Session,
    category_id: str,
    payload: CategoryUpdate,
) -> CategoryRead:
    cat_uuid = _parse_uuid(
        category_id,
        error_code="category_not_found",
        not_found_message="Category not found.",
    )
    category = db.scalar(select(Category).where(Category.id == cat_uuid))
    if category is None:
        raise AppException(
            message="Category not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="category_not_found",
        )

    for key, value in payload.model_dump(exclude_unset=True).items():
        setattr(category, key, value)

    try:
        db.commit()
        db.refresh(category)
    except IntegrityError as exc:
        db.rollback()
        raise AppException(
            message="Category update conflicts with an existing category.",
            status_code=status.HTTP_409_CONFLICT,
            error_code="category_conflict",
        ) from exc
    return CategoryRead.model_validate(category)


def create_product(db: Session, payload: ProductCreate) -> ProductRead:
    if payload.category_id is not None:
        cat = db.scalar(select(Category).where(Category.id == payload.category_id))
        if cat is None:
            raise AppException(
                message="Referenced category does not exist.",
                status_code=status.HTTP_404_NOT_FOUND,
                error_code="category_not_found",
            )

    product = Product(**payload.model_dump())
    try:
        db.add(product)
        db.commit()
        db.refresh(product)
    except IntegrityError as exc:
        db.rollback()
        raise AppException(
            message="A product with this SKU already exists.",
            status_code=status.HTTP_409_CONFLICT,
            error_code="product_sku_conflict",
        ) from exc

    loaded = db.scalar(
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.id == product.id)
    )
    return ProductRead.model_validate(loaded)


def update_product(
    db: Session,
    product_id: str,
    payload: ProductUpdate,
) -> ProductRead:
    prod_uuid = _parse_uuid(
        product_id,
        error_code="product_not_found",
        not_found_message="Product not found.",
    )
    product = db.scalar(
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.id == prod_uuid)
    )
    if product is None:
        raise AppException(
            message="Product not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="product_not_found",
        )

    updates = payload.model_dump(exclude_unset=True)
    if "category_id" in updates and updates["category_id"] is not None:
        cat = db.scalar(
            select(Category).where(Category.id == updates["category_id"])
        )
        if cat is None:
            raise AppException(
                message="Referenced category does not exist.",
                status_code=status.HTTP_404_NOT_FOUND,
                error_code="category_not_found",
            )

    next_price = updates.get("price", product.price)
    next_discount = updates.get("discount_price", product.discount_price)
    if next_discount is not None and next_discount > next_price:
        raise AppException(
            message="Discount price cannot exceed regular price.",
            status_code=422,
            error_code="invalid_discount_price",
        )

    for key, value in updates.items():
        setattr(product, key, value)

    try:
        db.commit()
        db.refresh(product)
    except IntegrityError as exc:
        db.rollback()
        raise AppException(
            message="Product update conflicts with an existing SKU.",
            status_code=status.HTTP_409_CONFLICT,
            error_code="product_sku_conflict",
        ) from exc

    loaded = db.scalar(
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.id == product.id)
    )
    return ProductRead.model_validate(loaded)


def update_product_stock(
    db: Session,
    product_id: str,
    stock_quantity: int,
) -> ProductRead:
    return update_product(
        db=db,
        product_id=product_id,
        payload=ProductUpdate(stock_quantity=stock_quantity),
    )


def deactivate_product(db: Session, product_id: str) -> ProductDeleteResponse:
    updated = update_product(
        db=db,
        product_id=product_id,
        payload=ProductUpdate(is_active=False),
    )
    return ProductDeleteResponse(
        message="Product deactivated.",
        product=updated,
    )
