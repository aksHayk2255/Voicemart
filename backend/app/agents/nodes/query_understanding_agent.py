"""Query Understanding Agent: expands natural-language shopping needs for RAG retrieval."""

import re
from decimal import Decimal
from typing import Any, Dict, List, Optional

from app.agents.nodes import complete_node, enter_node
from app.agents.state import AgentGraphState


def _extract_budget(message: str) -> Optional[str]:
    match = re.search(
        r"(?:under|below|within|less\s+than|max|budget(?:\s+of)?)\s*[₹rs.\s]*([\d,]+)",
        message,
        re.IGNORECASE,
    )
    if not match:
        return None
    raw = match.group(1).replace(",", "").strip()
    try:
        val = Decimal(raw)
        return str(val) if val > 0 else None
    except Exception:
        return None


def _extract_use_cases(lower: str) -> List[str]:
    use_case_map = (
        ("programming", "programming and software development"),
        ("coding", "software development"),
        ("long working hours", "extended ergonomic seating"),
        ("studying", "studying and desk focus"),
        ("study", "studying"),
        ("camera", "photography camera"),
        ("battery", "long battery endurance"),
        ("blind", "accessible voice and tactile navigation"),
        ("accessible", "accessibility support"),
    )
    found: List[str] = []
    for needle, label in use_case_map:
        if needle in lower and label not in found:
            found.append(label)
    return found


def run_query_understanding_agent(state: AgentGraphState) -> Dict[str, Any]:
    """Normalize query, detect use-cases/budget/personalization cues, and set context."""
    base = enter_node(state, "query_understanding_agent")
    message = state.get("original_message", "").strip()
    lower = message.lower()
    previous_req = state.get("previous_requirements") or {}

    extracted_budget = _extract_budget(message) or state.get("budget")
    if extracted_budget is None and previous_req.get("budget") is not None:
        # Keep prior budget for follow-ups like "Find an alternative to this product."
        if any(p in lower for p in ("this", "alternative", "similar", "better")):
            extracted_budget = str(previous_req["budget"])

    use_personalization = any(
        phrase in lower
        for phrase in (
            "preference",
            "preferences",
            "for me",
            "my style",
            "previous shopping",
            "personalized",
            "recommend",
            "suggest",
        )
    )
    is_contextual_product_ref = any(
        phrase in lower
        for phrase in (
            "this product",
            "this item",
            "why are you recommending",
            "alternative to this",
            "similar to this",
        )
    )

    target_product_id: Optional[str] = None
    target_product_name: Optional[str] = None
    if is_contextual_product_ref:
        slots = previous_req.get("selected_slots") or []
        grounded = previous_req.get("last_grounded_products") or []
        if slots and isinstance(slots[0], dict) and isinstance(slots[0].get("product"), dict):
            target_product_id = slots[0]["product"].get("id")
            target_product_name = slots[0]["product"].get("name")
        elif grounded and isinstance(grounded[0], dict):
            target_product_id = grounded[0].get("id")
            target_product_name = grounded[0].get("name")

    use_cases = _extract_use_cases(lower)
    semantic_query = message
    if target_product_name and is_contextual_product_ref:
        semantic_query = f"{message} {target_product_name}"

    understanding = {
        "semantic_query": semantic_query,
        "use_cases": use_cases,
        "budget": extracted_budget,
        "use_personalization": use_personalization,
        "is_contextual_product_ref": is_contextual_product_ref,
        "target_product_id": target_product_id,
        "target_product_name": target_product_name,
        "exclude_product_id": (
            target_product_id if "alternative" in lower or "similar" in lower else None
        ),
    }

    complete_node(
        "query_understanding_agent",
        summary=f"use_cases={len(use_cases)} personalization={use_personalization}",
    )
    return {
        **base,
        "query_understanding": understanding,
        "budget": extracted_budget,
        "shopping_requirements": {
            "intent": state.get("intent", "recommendation_request"),
            "message": message,
            "budget": extracted_budget,
            "currency": state.get("currency", "INR"),
            "items": [{"query": target_product_name or message, "quantity": 1}],
            "requires_clarification": False,
        },
    }
