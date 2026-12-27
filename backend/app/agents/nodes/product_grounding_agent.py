"""Product Grounding Agent: reconciles RAG hits strictly with PostgreSQL product rows."""

from typing import Any, Dict, List, Optional
import uuid

from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.agents.nodes import complete_node, enter_node
from app.agents.state import AgentGraphState
from app.models.product import Product
from app.schemas.product import ProductRead


def run_product_grounding_agent(
    state: AgentGraphState,
    *,
    db: Optional[Session],
) -> Dict[str, Any]:
    """Re-verify every retrieved candidate against authoritative live PostgreSQL rows."""
    base = enter_node(state, "product_grounding_agent")
    rag_results = list(state.get("rag_results") or [])
    if db is None or not rag_results:
        complete_node("product_grounding_agent", summary="grounded=0")
        return {
            **base,
            "product_candidates": {},
            "selected_products": [],
        }

    candidate_uuids: List[uuid.UUID] = []
    for entry in rag_results:
        raw_id = (entry.get("product") or {}).get("id")
        if not raw_id:
            continue
        try:
            candidate_uuids.append(uuid.UUID(str(raw_id)))
        except ValueError:
            continue

    live_map: Dict[str, Dict[str, Any]] = {}
    if candidate_uuids:
        rows = db.scalars(
            select(Product)
            .options(selectinload(Product.category))
            .where(Product.id.in_(candidate_uuids), Product.is_active.is_(True))
        ).all()
        for row in rows:
            prod_read = ProductRead.model_validate(row)
            dumped = prod_read.model_dump(mode="json")
            dumped["effective_price"] = str(prod_read.effective_price)
            live_map[str(row.id)] = dumped

    grounded_candidates: List[Dict[str, Any]] = []
    grounded_rag_results: List[Dict[str, Any]] = []
    for entry in rag_results:
        pid = str((entry.get("product") or {}).get("id") or "")
        live_prod = live_map.get(pid)
        if live_prod is None:
            continue
        grounded_candidates.append(live_prod)
        grounded_rag_results.append({**entry, "product": live_prod})

    selected_entries: List[Dict[str, Any]] = []
    if grounded_candidates:
        selected_entries.append(
            {
                "slot_key": "rag_primary",
                "slot_query": state.get("original_message", "recommendation"),
                "quantity": 1,
                "product": grounded_candidates[0],
            }
        )

    complete_node(
        "product_grounding_agent",
        summary=f"grounded={len(grounded_candidates)}",
    )
    return {
        **base,
        "rag_results": grounded_rag_results,
        "product_candidates": {"rag_primary": grounded_candidates},
        "selected_products": selected_entries,
    }
