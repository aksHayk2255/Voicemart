"""Authenticated persistent shopping cart endpoints."""

import uuid

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.database.session import get_db
from app.models.user import User
from app.schemas.cart import (
    CartItemAddRequest,
    CartItemUpdateRequest,
    CartRead,
    CartSummaryRead,
)
from app.services import cart_service

router = APIRouter(prefix="/cart", tags=["cart"])


@router.get("", response_model=CartRead)
def get_cart(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CartRead:
    """Return the authenticated user's single active shopping cart."""
    return cart_service.get_cart(db, user_id=current_user.id)


@router.get("/summary", response_model=CartSummaryRead)
def get_cart_summary(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CartSummaryRead:
    """Return authoritative totals and stock checks for the user's active cart."""
    return cart_service.get_cart_summary(db, user_id=current_user.id)


@router.post("/items", response_model=CartRead)
def add_cart_item(
    payload: CartItemAddRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CartRead:
    """Add a PostgreSQL catalog product to the active cart (price derived server-side)."""
    return cart_service.add_item_to_cart(
        db,
        user_id=current_user.id,
        product_id=payload.product_id,
        quantity=payload.quantity,
    )


@router.put("/items/{item_id}", response_model=CartRead)
def update_cart_item(
    item_id: uuid.UUID,
    payload: CartItemUpdateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CartRead:
    """Update quantity for an owned cart item and recalculate totals."""
    return cart_service.update_cart_item(
        db,
        user_id=current_user.id,
        item_id=item_id,
        quantity=payload.quantity,
    )


@router.delete("/items/{item_id}", response_model=CartRead)
def delete_cart_item(
    item_id: uuid.UUID,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CartRead:
    """Remove an owned item from the active cart."""
    return cart_service.remove_cart_item(
        db,
        user_id=current_user.id,
        item_id=item_id,
    )


@router.delete("", response_model=CartRead)
def clear_cart(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CartRead:
    """Empty all items from the user's active cart."""
    return cart_service.clear_cart(db, user_id=current_user.id)
