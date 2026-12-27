"""Catalog Intelligence Agent: verifies price history, freshness, stock, and alternatives."""

import re
from typing import Any, Dict, List, Optional
import uuid

from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, selectinload

from app.agents.nodes import append_error, complete_node, enter_node
from app.agents.state import AgentGraphState
from app.models.product import Product
from app.schemas.product import ProductRead
from app.services.product_intelligence_service import (
    get_price_history_and_freshness,
    get_product_intelligence,
)


def _resolve_target_product(
    db: Session,
    *,
    message: str,
    previous_req: Dict[str, Any],
) -> Optional[Product]:
    """Resolve target product from conversational context or explicit product keyword."""
    lower = message.lower()
    slots = previous_req.get("selected_slots") or []
    grounded = previous_req.get("last_grounded_products") or []

    # Explicit search keyword when user asks e.g. "price history of ErgoMesh Chair"
    cleaned = re.sub(
        r"(what is the|check|show|get|verify|is|this|price history|price drop|price trend|stock availability|availability|freshness|of|for|in stock|\?)",
        " ",
        lower,
    )
    tokens = [t.strip() for t in re.split(r"\s+", cleaned) if len(t.strip()) >= 3]

    if tokens:
        stmt = (
            select(Product)
            .options(selectinload(Product.category))
            .where(Product.is_active.is_(True))
        )
        for token in tokens[:3]:
            stmt = stmt.where(
                Product.name.ilike(f"%{token}%")
                | Product.description.ilike(f"%{token}%")
                | Product.brand.ilike(f"%{token}%")
            )
            match = db.execute(stmt.limit(1)).scalar_one_or_none()
            if match is not None:
                return match

    # Fall back to last focused product in session context
    target_id: Optional[str] = None
    if slots and isinstance(slots[0], dict) and isinstance(slots[0].get("product"), dict):
        target_id = str(slots[0]["product"].get("id") or "")
    elif grounded and isinstance(grounded[0], dict):
        target_id = str(grounded[0].get("id") or "")

    if target_id:
        try:
            prod = db.execute(
                select(Product)
                .options(selectinload(Product.category))
                .where(Product.id == uuid.UUID(target_id), Product.is_active.is_(True))
            ).scalar_one_or_none()
            if prod is not None:
                return prod
        except ValueError:
            pass
    return None


def _find_category_alternatives(db: Session, product: Product) -> List[Dict[str, Any]]:
    stmt = (
        select(Product)
        .options(selectinload(Product.category))
        .where(
            Product.category_id == product.category_id,
            Product.id != product.id,
            Product.is_active.is_(True),
            Product.stock_quantity > 0,
        )
        .order_by(Product.price.asc())
        .limit(3)
    )
    rows = db.execute(stmt).scalars().all()
    return [ProductRead.model_validate(r).model_dump(mode="json") for r in rows]


def run_catalog_intelligence_agent(
    state: AgentGraphState,
    *,
    db: Optional[Session],
) -> Dict[str, Any]:
    """Answer price-history, freshness, and stock verification queries from PostgreSQL."""
    base = enter_node(state, "catalog_intelligence_agent")
    if db is None:
        errors = append_error(
            state,
            code="database_unavailable",
            message="Database unavailable for price and stock verification.",
        )
        complete_node("catalog_intelligence_agent", summary="database_unavailable")
        return {**base, "errors": errors}

    message = state.get("original_message", "")
    previous_req = state.get("previous_requirements") or {}
    intent = state.get("intent", "price_history_inquiry")

    try:
        product = _resolve_target_product(db, message=message, previous_req=previous_req)
        if product is None:
            complete_node("catalog_intelligence_agent", summary="product_not_resolved")
            return {
                **base,
                "price_intelligence": {
                    "found": False,
                    "reply": (
                        "Please specify which product you want me to check for price history, "
                        "freshness, or stock availability."
                    ),
                },
            }

        history = get_price_history_and_freshness(db, product_id=product.id)
        intel = get_product_intelligence(db, product_id=product.id)
        alternatives = _find_category_alternatives(db, product) if not product.is_available else []

        prod_dump = ProductRead.model_validate(product).model_dump(mode="json")
        if intent == "availability_verification":
            if product.is_available:
                reply = (
                    f"{product.name} is currently in stock ({product.stock_quantity} available) "
                    f"at ₹{history.effective_price}. {history.freshness.notice}"
                )
            else:
                alt_note = (
                    f" In-stock alternative: {alternatives[0]['name']} at ₹{alternatives[0]['effective_price']}."
                    if alternatives
                    else " No in-stock alternatives in this category are currently available."
                )
                reply = f"{product.name} is currently out of stock.{alt_note}"
        else:
            change_note = ""
            if history.previous_price is not None and history.price_change is not None:
                if history.price_change < 0:
                    change_note = f" Price dropped by ₹{abs(history.price_change)} from ₹{history.previous_price}."
                elif history.price_change > 0:
                    change_note = f" Price increased by ₹{history.price_change} from ₹{history.previous_price}."
                else:
                    change_note = f" Unchanged from previous observation of ₹{history.previous_price}."
            missing_note = (
                f" Missing specifications: {', '.join(intel.missing_specifications[:3])}."
                if intel.missing_specifications
                else ""
            )
            reply = (
                f"{product.name} current price is ₹{history.effective_price} "
                f"({len(history.observations)} observation(s)).{change_note} "
                f"Freshness status: {history.freshness.status}. {history.freshness.notice}{missing_note}"
            ).strip()

        complete_node(
            "catalog_intelligence_agent",
            summary=f"product={product.sku} obs={len(history.observations)} freshness={history.freshness.status}",
        )
        return {
            **base,
            "selected_products": [{"slot_key": product.name, "quantity": 1, "product": prod_dump}],
            "product_candidates": {
                product.name: [prod_dump, *alternatives],
            },
            "price_intelligence": {
                "found": True,
                "product_id": str(product.id),
                "product_name": product.name,
                "freshness": history.freshness.model_dump(mode="json"),
                "current_price": str(history.current_price),
                "effective_price": str(history.effective_price),
                "previous_price": str(history.previous_price) if history.previous_price is not None else None,
                "observation_count": len(history.observations),
                "missing_specifications": intel.missing_specifications,
                "reply": reply,
            },
        }
    except SQLAlchemyError as exc:
        errors = append_error(state, code="database_unavailable", message=str(exc))
        complete_node("catalog_intelligence_agent", summary="database_unavailable")
        return {**base, "errors": errors}
