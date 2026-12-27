"""Product Search Agent: queries authoritative PostgreSQL catalog records."""

import uuid
from decimal import Decimal
from typing import Any, Dict, List, Optional

from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.agents.nodes import append_error, complete_node, enter_node, to_decimal
from app.agents.state import AgentGraphState
from app.core.exceptions import AppException
from app.models.product import Category
from app.schemas.assistant import GeminiExtractedRequirements
from app.schemas.product import ProductRead
from app.services import product_service


def _resolve_category_id(db: Session, category_name: Optional[str]) -> Optional[str]:
    if not category_name:
        return None
    normalized = category_name.strip().lower()
    categories = db.scalars(
        select(Category).where(Category.is_active.is_(True))
    ).all()
    for cat in categories:
        if cat.name.lower() == normalized or cat.slug.lower() == normalized:
            return str(cat.id)
    for cat in categories:
        if normalized in cat.name.lower() or cat.name.lower() in normalized:
            return str(cat.id)
    return None


def _serialize_product(prod: ProductRead) -> Dict[str, Any]:
    data = prod.model_dump(mode="json")
    data["effective_price"] = str(prod.effective_price)
    return data


def _select_primary_candidate(
    candidates: List[Dict[str, Any]],
    *,
    prefer_cheapest: bool,
    exclude_product_id: Optional[str] = None,
    prefer_product_id: Optional[str] = None,
) -> Optional[Dict[str, Any]]:
    if not candidates:
        return None

    pool = list(candidates)
    if exclude_product_id:
        filtered = [c for c in pool if str(c.get("id")) != exclude_product_id]
        if filtered:
            pool = filtered

    in_stock_pool = [c for c in pool if c.get("is_available")]
    working = in_stock_pool if in_stock_pool else pool

    if prefer_product_id and not prefer_cheapest:
        for cand in working:
            if str(cand.get("id")) == prefer_product_id:
                return cand

    if prefer_cheapest:
        working = sorted(
            working,
            key=lambda c: to_decimal(c.get("effective_price")),
        )
        return working[0]

    # Prefer featured real items first for natural starter setups (e.g., Chair ₹3,200 / Table ₹4,800 / Lamp ₹1,500)
    featured = [c for c in working if c.get("is_featured")]
    return featured[0] if featured else working[0]


def run_product_search_agent(
    state: AgentGraphState,
    *,
    db: Optional[Session],
) -> Dict[str, Any]:
    """Retrieve matching PostgreSQL products for every extracted shopping requirement."""
    base = enter_node(state, "product_search_agent")

    if db is None:
        errors = append_error(
            state,
            code="database_unavailable",
            message="Database session is unavailable for product search.",
        )
        complete_node("product_search_agent", summary="database_unavailable")
        return {
            **base,
            "product_candidates": {},
            "selected_products": [],
            "errors": errors,
            "fallback_reason": state.get("fallback_reason") or "database_unavailable",
        }

    try:
        req = GeminiExtractedRequirements.model_validate(
            state.get("shopping_requirements") or {}
        )
    except Exception:
        complete_node("product_search_agent", summary="no_valid_requirements")
        return {
            **base,
            "product_candidates": {},
            "selected_products": [],
        }

    intent = state.get("intent", req.intent)
    previous_raw = state.get("previous_requirements") or {}
    previous_selected_map = {
        str(item.get("slot_query", "")).lower(): str(item.get("product", {}).get("id", ""))
        for item in (previous_raw.get("selected_slots") or [])
        if isinstance(item, dict)
    }

    candidates_by_slot: Dict[str, List[Dict[str, Any]]] = {}
    selected_products: List[Dict[str, Any]] = []
    errors = list(state.get("errors") or [])

    try:
        for idx, item in enumerate(req.items[:5]):
            slot_key = f"{idx}:{item.query.lower()}"
            category_id = _resolve_category_id(db, item.category)
            max_price = item.max_price if item.max_price is not None else req.budget
            brand_filter = item.brand or req.preferred_brand
            in_stock_filter = (
                True if (item.in_stock_only or req.availability_required) else None
            )

            is_targeted_replacement = intent == "replace_item" and bool(
                item.target_slot or len(req.items) == 1
            )
            slot_prefer_cheapest = (
                intent == "cheaper_alternatives" or is_targeted_replacement
            )
            slot_sort_by = "price" if slot_prefer_cheapest else "created_at"
            slot_sort_order = "asc" if slot_sort_by == "price" else "desc"

            result = product_service.list_products(
                db,
                page=1,
                page_size=8,
                category_id=category_id,
                search=item.query,
                brand=brand_filter,
                max_price=max_price,
                sort_by=slot_sort_by,
                sort_order=slot_sort_order,
                in_stock=in_stock_filter,
            )

            # Relax category constraint only if strict category filter produced zero matches
            if result.total == 0 and category_id is not None:
                result = product_service.list_products(
                    db,
                    page=1,
                    page_size=8,
                    category_id=None,
                    search=item.query,
                    brand=brand_filter,
                    max_price=max_price,
                    sort_by=slot_sort_by,
                    sort_order=slot_sort_order,
                    in_stock=in_stock_filter,
                )

            serialized_list = [_serialize_product(p) for p in result.items]
            candidates_by_slot[slot_key] = serialized_list

            prev_slot_id = previous_selected_map.get(item.query.lower())
            exclude_id: Optional[str] = None
            prefer_id: Optional[str] = None
            if is_targeted_replacement:
                target_key = (item.target_slot or item.query).lower()
                exclude_id = previous_selected_map.get(target_key) or prev_slot_id
            elif prev_slot_id and intent != "cheaper_alternatives":
                prefer_id = prev_slot_id

            chosen = _select_primary_candidate(
                serialized_list,
                prefer_cheapest=slot_prefer_cheapest,
                exclude_product_id=exclude_id,
                prefer_product_id=prefer_id,
            )
            if chosen is not None:
                selected_products.append(
                    {
                        "slot_key": slot_key,
                        "slot_query": item.query,
                        "category": item.category,
                        "quantity": item.quantity,
                        "brand_preference": brand_filter,
                        "product": chosen,
                    }
                )
    except AppException as exc:
        errors = append_error(state, code=exc.error_code, message=exc.message)
        complete_node("product_search_agent", summary=f"error={exc.error_code}")
        return {
            **base,
            "product_candidates": candidates_by_slot,
            "selected_products": selected_products,
            "errors": errors,
        }
    except SQLAlchemyError as exc:
        errors = append_error(
            state,
            code="database_unavailable",
            message="Database error while searching products.",
        )
        complete_node("product_search_agent", summary="database_unavailable")
        return {
            **base,
            "product_candidates": {},
            "selected_products": [],
            "errors": errors,
            "fallback_reason": state.get("fallback_reason") or "database_unavailable",
        }

    complete_node(
        "product_search_agent",
        summary=f"slots={len(req.items)} selected={len(selected_products)}",
    )
    return {
        **base,
        "product_candidates": candidates_by_slot,
        "selected_products": selected_products,
        "errors": errors,
    }
