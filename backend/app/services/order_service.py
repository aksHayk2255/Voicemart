"""Transactional checkout, order history, and cancellation service."""

import logging
import uuid
from decimal import Decimal
from typing import List, Optional

from fastapi import status
from sqlalchemy import desc, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, selectinload

from app.core.exceptions import AppException
from app.core.metrics import get_operational_metrics
from app.models.product import Product
from app.models.shopping import CartItem, Order, OrderItem, ShoppingCart
from app.models.user import User
from app.schemas.shopping import CheckoutRequest, OrderRead

logger = logging.getLogger("app.services.order")


def _load_order(
    db: Session,
    *,
    order_id: uuid.UUID,
    user_id: uuid.UUID,
) -> Optional[Order]:
    stmt = (
        select(Order)
        .options(selectinload(Order.items))
        .where(Order.id == order_id, Order.user_id == user_id)
        .execution_options(populate_existing=True)
    )
    return db.scalar(stmt)


def _find_by_idempotency_key(
    db: Session,
    *,
    user_id: uuid.UUID,
    idempotency_key: str,
) -> Optional[Order]:
    stmt = (
        select(Order)
        .options(selectinload(Order.items))
        .where(
            Order.user_id == user_id,
            Order.idempotency_key == idempotency_key,
        )
    )
    return db.scalar(stmt)


def checkout_cart(
    db: Session,
    *,
    user: User,
    payload: CheckoutRequest,
) -> OrderRead:
    """Validate cart, lock products, compute PostgreSQL totals, deduct stock, and create order."""
    clean_key = payload.idempotency_key.strip() if payload.idempotency_key else None
    if clean_key:
        existing = _find_by_idempotency_key(
            db, user_id=user.id, idempotency_key=clean_key
        )
        if existing is not None:
            return OrderRead.model_validate(existing)

    cart = db.scalar(
        select(ShoppingCart)
        .options(selectinload(ShoppingCart.items))
        .where(
            ShoppingCart.user_id == user.id,
            ShoppingCart.status == "active",
        )
    )
    if cart is None or not cart.items:
        get_operational_metrics().record_checkout(success=False)
        raise AppException(
            message="Cannot place an order with an empty shopping cart.",
            status_code=status.HTTP_400_BAD_REQUEST,
            error_code="empty_cart",
        )

    if (
        payload.payment_method == "simulated_online_payment"
        and payload.simulate_payment_failure
    ):
        get_operational_metrics().record_checkout(success=False)
        raise AppException(
            message=(
                "Simulated online payment failed. Your cart items are preserved; "
                "please retry or select Cash on Delivery."
            ),
            status_code=status.HTTP_402_PAYMENT_REQUIRED,
            error_code="simulated_payment_failed",
        )

    # Sort product IDs deterministically to avoid lock contention across concurrent checkouts
    ordered_cart_items = sorted(cart.items, key=lambda c: str(c.product_id))
    product_ids = [item.product_id for item in ordered_cart_items]

    locked_products = db.scalars(
        select(Product).where(Product.id.in_(product_ids)).with_for_update()
    ).all()
    product_map = {prod.id: prod for prod in locked_products}

    subtotal = Decimal("0.00")
    total_amount = Decimal("0.00")
    order_items: List[OrderItem] = []

    for cart_item in ordered_cart_items:
        prod = product_map.get(cart_item.product_id)
        if prod is None or not prod.is_active:
            db.rollback()
            raise AppException(
                message="One or more products in your cart are no longer available.",
                status_code=status.HTTP_400_BAD_REQUEST,
                error_code="product_unavailable",
            )
        if prod.stock_quantity < cart_item.quantity:
            db.rollback()
            raise AppException(
                message=(
                    f"Insufficient stock for {prod.name}. "
                    f"Requested {cart_item.quantity}, available {prod.stock_quantity}."
                ),
                status_code=status.HTTP_409_CONFLICT,
                error_code="insufficient_stock",
            )

        unit_price = prod.effective_price.quantize(Decimal("0.01"))
        regular_line = (prod.price * cart_item.quantity).quantize(Decimal("0.01"))
        line_total = (unit_price * cart_item.quantity).quantize(Decimal("0.01"))

        subtotal += regular_line
        total_amount += line_total
        prod.stock_quantity -= cart_item.quantity

        order_items.append(
            OrderItem(
                product_id=prod.id,
                product_name_snapshot=prod.name,
                quantity=cart_item.quantity,
                unit_price=unit_price,
                line_total=line_total,
            )
        )

    discount = max(Decimal("0.00"), (subtotal - total_amount).quantize(Decimal("0.01")))
    payment_status = (
        "simulated_success"
        if payload.payment_method == "simulated_online_payment"
        else "cod_pending"
    )
    order_notes = payload.notes.strip() if payload.notes else None
    if payload.payment_method == "simulated_online_payment":
        sim_note = "Simulated online payment (no real money charged)."
        order_notes = f"{order_notes} | {sim_note}" if order_notes else sim_note

    order = Order(
        user_id=user.id,
        order_number=f"VM-{uuid.uuid4().hex[:8].upper()}",
        status="confirmed",
        subtotal=subtotal.quantize(Decimal("0.01")),
        discount=discount,
        total_amount=total_amount.quantize(Decimal("0.01")),
        currency="INR",
        payment_method=payload.payment_method,
        payment_status=payment_status,
        shipping_address=payload.delivery_address.strip(),
        recipient_name=(payload.recipient_name or user.full_name).strip(),
        phone_number=(payload.phone_number or user.phone_number),
        idempotency_key=clean_key,
        notes=order_notes,
        items=order_items,
    )
    db.add(order)

    # Clear active cart items once order is staged in the transaction
    for item in list(cart.items):
        db.delete(item)

    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        if clean_key:
            existing = _find_by_idempotency_key(
                db, user_id=user.id, idempotency_key=clean_key
            )
            if existing is not None:
                return OrderRead.model_validate(existing)
        raise

    created = _load_order(db, order_id=order.id, user_id=user.id)
    get_operational_metrics().record_checkout(success=True)
    logger.info(
        "order_created user_id=%s order_number=%s total=%s method=%s",
        user.id,
        order.order_number,
        order.total_amount,
        order.payment_method,
    )
    return OrderRead.model_validate(created)


def list_orders(db: Session, *, user_id: uuid.UUID) -> List[OrderRead]:
    """Return authenticated user's orders newest-first."""
    stmt = (
        select(Order)
        .options(selectinload(Order.items))
        .where(Order.user_id == user_id)
        .order_by(desc(Order.created_at))
    )
    orders = db.scalars(stmt).all()
    return [OrderRead.model_validate(order) for order in orders]


def get_order_detail(
    db: Session,
    *,
    user_id: uuid.UUID,
    order_id: uuid.UUID,
) -> OrderRead:
    order = _load_order(db, order_id=order_id, user_id=user_id)
    if order is None:
        raise AppException(
            message="Order not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="order_not_found",
        )
    return OrderRead.model_validate(order)


def cancel_order(
    db: Session,
    *,
    user_id: uuid.UUID,
    order_id: uuid.UUID,
    reason: Optional[str] = None,
) -> OrderRead:
    """Cancel an eligible user-owned order and restore product stock transactionally."""
    order = _load_order(db, order_id=order_id, user_id=user_id)
    if order is None:
        raise AppException(
            message="Order not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="order_not_found",
        )

    if order.status == "cancelled":
        return OrderRead.model_validate(order)

    if order.status in ("shipped", "delivered"):
        raise AppException(
            message=f"Order {order.order_number} has already been {order.status} and cannot be cancelled.",
            status_code=status.HTTP_400_BAD_REQUEST,
            error_code="order_cannot_cancel",
        )

    product_ids = sorted({item.product_id for item in order.items}, key=str)
    if product_ids:
        locked_products = db.scalars(
            select(Product).where(Product.id.in_(product_ids)).with_for_update()
        ).all()
        prod_map = {p.id: p for p in locked_products}
        for item in order.items:
            prod = prod_map.get(item.product_id)
            if prod is not None:
                prod.stock_quantity += item.quantity

    order.status = "cancelled"
    if reason and reason.strip():
        cancel_note = f"Cancelled: {reason.strip()}"
        order.notes = f"{order.notes} | {cancel_note}" if order.notes else cancel_note

    db.commit()
    updated = _load_order(db, order_id=order.id, user_id=user_id)
    logger.info("order_cancelled user_id=%s order_number=%s", user_id, order.order_number)
    return OrderRead.model_validate(updated)

