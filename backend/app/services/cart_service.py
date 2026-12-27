"""Service layer for persistent per-user shopping carts and backend pricing calculations."""

import logging
import uuid
from decimal import Decimal
from typing import List

from fastapi import status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, selectinload

from app.core.exceptions import AppException
from app.models.product import Product
from app.models.shopping import CartItem, ShoppingCart
from app.schemas.cart import CartItemRead, CartRead, CartSummaryRead
from app.schemas.product import ProductRead

logger = logging.getLogger("app.services.cart")


def _load_active_cart(db: Session, user_id: uuid.UUID) -> ShoppingCart | None:
    stmt = (
        select(ShoppingCart)
        .options(
            selectinload(ShoppingCart.items)
            .selectinload(CartItem.product)
            .selectinload(Product.category)
        )
        .where(
            ShoppingCart.user_id == user_id,
            ShoppingCart.status == "active",
        )
        .execution_options(populate_existing=True)
    )
    return db.scalar(stmt)


def get_or_create_active_cart(db: Session, user_id: uuid.UUID) -> ShoppingCart:
    """Return the user's single active ShoppingCart, creating one safely if absent."""
    cart = _load_active_cart(db, user_id)
    if cart is not None:
        return cart

    cart = ShoppingCart(user_id=user_id, status="active")
    db.add(cart)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
    reloaded = _load_active_cart(db, user_id)
    if reloaded is None:
        raise AppException(
            message="Unable to initialize active shopping cart.",
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            error_code="cart_initialization_failed",
        )
    return reloaded


def build_cart_read(cart: ShoppingCart) -> CartRead:
    """Recalculate subtotal, discount, total, and availability from current DB records."""
    item_reads: List[CartItemRead] = []
    subtotal = Decimal("0.00")
    total_amount = Decimal("0.00")
    item_count = 0
    unavailable_items: List[str] = []

    for item in cart.items:
        prod = item.product
        unit_price = prod.effective_price if prod is not None else item.unit_price
        regular_price = prod.price if prod is not None else unit_price
        line_total = (unit_price * item.quantity).quantize(Decimal("0.01"))
        regular_line = (regular_price * item.quantity).quantize(Decimal("0.01"))

        subtotal += regular_line
        total_amount += line_total
        item_count += item.quantity

        if prod is None or not prod.is_active or prod.stock_quantity < item.quantity:
            unavailable_items.append(
                prod.name if prod is not None else str(item.product_id)
            )

        item_reads.append(
            CartItemRead(
                id=item.id,
                cart_id=item.cart_id,
                product_id=item.product_id,
                quantity=item.quantity,
                unit_price=unit_price,
                line_total=line_total,
                product=ProductRead.model_validate(prod) if prod is not None else None,
                created_at=item.created_at,
                updated_at=item.updated_at,
            )
        )

    discount = max(Decimal("0.00"), (subtotal - total_amount).quantize(Decimal("0.01")))
    summary = CartSummaryRead(
        cart_id=cart.id,
        item_count=item_count,
        distinct_items=len(item_reads),
        subtotal=subtotal.quantize(Decimal("0.01")),
        discount=discount,
        total_amount=total_amount.quantize(Decimal("0.01")),
        currency="INR",
        unavailable_items=unavailable_items,
    )
    return CartRead(
        id=cart.id,
        user_id=cart.user_id,
        status=cart.status,
        items=item_reads,
        summary=summary,
        created_at=cart.created_at,
        updated_at=cart.updated_at,
    )


def get_cart(db: Session, *, user_id: uuid.UUID) -> CartRead:
    cart = get_or_create_active_cart(db, user_id)
    return build_cart_read(cart)


def get_cart_summary(db: Session, *, user_id: uuid.UUID) -> CartSummaryRead:
    return get_cart(db, user_id=user_id).summary


def add_item_to_cart(
    db: Session,
    *,
    user_id: uuid.UUID,
    product_id: uuid.UUID,
    quantity: int,
) -> CartRead:
    """Add product or increment quantity using authoritative DB price & stock checks."""
    if quantity < 1:
        raise AppException(
            message="Quantity must be at least 1.",
            status_code=422,
            error_code="invalid_quantity",
        )

    product = db.scalar(
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.id == product_id, Product.is_active.is_(True))
    )
    if product is None:
        raise AppException(
            message="Product not found or no longer available.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="product_not_found",
        )

    if product.stock_quantity <= 0:
        raise AppException(
            message=f"{product.name} is currently out of stock.",
            status_code=status.HTTP_400_BAD_REQUEST,
            error_code="out_of_stock",
        )

    cart = get_or_create_active_cart(db, user_id)
    existing = next((i for i in cart.items if i.product_id == product.id), None)
    new_qty = (existing.quantity + quantity) if existing is not None else quantity

    if new_qty > product.stock_quantity:
        raise AppException(
            message=(
                f"Only {product.stock_quantity} unit(s) of {product.name} "
                f"are available in stock."
            ),
            status_code=status.HTTP_400_BAD_REQUEST,
            error_code="insufficient_stock",
        )

    if existing is not None:
        existing.quantity = new_qty
        existing.unit_price = product.effective_price
    else:
        db.add(
            CartItem(
                cart_id=cart.id,
                product_id=product.id,
                quantity=quantity,
                unit_price=product.effective_price,
            )
        )

    db.commit()
    db.expire_all()
    refreshed = get_or_create_active_cart(db, user_id)
    logger.info("cart_item_added user_id=%s product_id=%s qty=%d", user_id, product.id, new_qty)
    return build_cart_read(refreshed)


def _get_owned_cart_item(
    db: Session,
    *,
    user_id: uuid.UUID,
    item_id: uuid.UUID,
) -> CartItem:
    stmt = (
        select(CartItem)
        .join(ShoppingCart, CartItem.cart_id == ShoppingCart.id)
        .options(selectinload(CartItem.product))
        .where(
            CartItem.id == item_id,
            ShoppingCart.user_id == user_id,
            ShoppingCart.status == "active",
        )
    )
    item = db.scalar(stmt)
    if item is None:
        raise AppException(
            message="Cart item not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="cart_item_not_found",
        )
    return item


def update_cart_item(
    db: Session,
    *,
    user_id: uuid.UUID,
    item_id: uuid.UUID,
    quantity: int,
) -> CartRead:
    """Update line-item quantity with stock validation & user ownership check."""
    item = _get_owned_cart_item(db, user_id=user_id, item_id=item_id)
    product = item.product
    if product is None or not product.is_active:
        raise AppException(
            message="This product is no longer available.",
            status_code=status.HTTP_400_BAD_REQUEST,
            error_code="product_unavailable",
        )
    if quantity > product.stock_quantity:
        raise AppException(
            message=(
                f"Only {product.stock_quantity} unit(s) of {product.name} "
                f"are available in stock."
            ),
            status_code=status.HTTP_400_BAD_REQUEST,
            error_code="insufficient_stock",
        )

    item.quantity = quantity
    item.unit_price = product.effective_price
    db.commit()
    db.expire_all()
    refreshed = get_or_create_active_cart(db, user_id)
    logger.info("cart_item_updated user_id=%s item_id=%s qty=%d", user_id, item_id, quantity)
    return build_cart_read(refreshed)


def remove_cart_item(
    db: Session,
    *,
    user_id: uuid.UUID,
    item_id: uuid.UUID,
) -> CartRead:
    """Delete one owned line item from the active cart."""
    item = _get_owned_cart_item(db, user_id=user_id, item_id=item_id)
    db.delete(item)
    db.commit()
    db.expire_all()
    refreshed = get_or_create_active_cart(db, user_id)
    logger.info("cart_item_removed user_id=%s item_id=%s", user_id, item_id)
    return build_cart_read(refreshed)


def clear_cart(db: Session, *, user_id: uuid.UUID) -> CartRead:
    """Remove all items from the user's active cart."""
    cart = get_or_create_active_cart(db, user_id)
    for item in list(cart.items):
        db.delete(item)
    db.commit()
    db.expire_all()
    refreshed = get_or_create_active_cart(db, user_id)
    logger.info("cart_cleared user_id=%s", user_id)
    return build_cart_read(refreshed)

