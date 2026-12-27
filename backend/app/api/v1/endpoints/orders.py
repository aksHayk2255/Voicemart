"""Authenticated checkout and order management endpoints."""

import uuid
from typing import List, Optional

from fastapi import APIRouter, Body, Depends, Header, status
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.database.session import get_db
from app.models.user import User
from app.schemas.shopping import CheckoutRequest, OrderCancelRequest, OrderRead
from app.services import order_service

router = APIRouter(prefix="/orders", tags=["orders"])


@router.post("/checkout", response_model=OrderRead, status_code=status.HTTP_201_CREATED)
def checkout_order(
    payload: CheckoutRequest,
    idempotency_key: Optional[str] = Header(default=None, alias="Idempotency-Key"),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> OrderRead:
    """Create a PostgreSQL order from the active cart within a stock-safe transaction."""
    effective_payload = payload
    if payload.idempotency_key is None and idempotency_key:
        effective_payload = payload.model_copy(update={"idempotency_key": idempotency_key})
    return order_service.checkout_cart(
        db,
        user=current_user,
        payload=effective_payload,
    )


@router.get("", response_model=List[OrderRead])
def list_orders(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[OrderRead]:
    """List orders belonging exclusively to the authenticated user."""
    return order_service.list_orders(db, user_id=current_user.id)


@router.get("/{order_id}", response_model=OrderRead)
def get_order_details(
    order_id: uuid.UUID,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> OrderRead:
    """Retrieve one user-owned order with item price/name snapshots."""
    return order_service.get_order_detail(
        db,
        user_id=current_user.id,
        order_id=order_id,
    )


@router.post("/{order_id}/cancel", response_model=OrderRead)
def cancel_order(
    order_id: uuid.UUID,
    payload: Optional[OrderCancelRequest] = Body(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> OrderRead:
    """Cancel an eligible user-owned order and restore inventory stock."""
    return order_service.cancel_order(
        db,
        user_id=current_user.id,
        order_id=order_id,
        reason=payload.reason if payload else None,
    )
