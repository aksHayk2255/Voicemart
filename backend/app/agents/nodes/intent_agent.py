"""Intent Agent: deterministic fast-path intent detection including cart and order commands."""

import re
from typing import Any, Dict, Optional

from app.agents.nodes import complete_node, enter_node
from app.agents.state import AgentGraphState

_HELP_EXACT = {
    "help",
    "hi",
    "hello",
    "hey",
    "what can you do",
    "commands",
}

CART_AND_ORDER_INTENTS = frozenset(
    {
        "add_to_cart",
        "remove_from_cart",
        "update_cart_quantity",
        "view_cart",
        "cart_total",
        "checkout",
        "order_history",
        "order_status",
        "cancel_order",
    }
)


def classify_intent_deterministic(
    message: str,
    *,
    has_previous_items: bool = False,
    has_pending_checkout: bool = False,
    has_cart_context: bool = False,
) -> tuple[str, str]:
    """Classify obvious intents deterministically to minimize unnecessary Gemini calls."""
    lower = message.strip().lower()
    if not lower:
        return "clarification_needed", "deterministic"

    normalized = re.sub(r"[?.!,]+$", "", lower).strip()
    if normalized in _HELP_EXACT or lower.startswith("help me understand what"):
        return "general_help", "deterministic"

    # Explicit voice confirmation for a pending checkout turn
    if has_pending_checkout and (
        normalized in {"yes", "confirm", "confirm order", "yes confirm", "place it", "proceed"}
        or "confirm order" in lower
        or "confirm my order" in lower
        or "yes, confirm" in lower
        or "yes confirm" in lower
    ):
        return "checkout", "deterministic"

    # Order cancellation
    if any(
        phrase in lower
        for phrase in ("cancel order", "cancel my order", "cancel the order", "cancel last order")
    ):
        return "cancel_order", "deterministic"

    # Order history & status
    if any(
        phrase in lower
        for phrase in (
            "previous order",
            "past order",
            "order history",
            "my orders",
            "recent orders",
        )
    ):
        return "order_history", "deterministic"

    if any(
        phrase in lower
        for phrase in ("order status", "where is my order", "track my order", "status of order")
    ):
        return "order_status", "deterministic"

    # Checkout / place order
    if any(
        phrase in lower
        for phrase in (
            "checkout",
            "check out",
            "place my order",
            "place order",
            "confirm my order",
            "confirm order",
            "cash on delivery",
            "simulated online payment",
        )
    ):
        return "checkout", "deterministic"

    # Cart total / amount due
    if any(
        phrase in lower
        for phrase in (
            "how much do i need to pay",
            "how much to pay",
            "cart total",
            "total in my cart",
            "amount to pay",
        )
    ):
        return "cart_total", "deterministic"

    # View cart
    if any(
        phrase in lower
        for phrase in (
            "show my cart",
            "open my cart",
            "open cart",
            "view cart",
            "what is in my cart",
            "what's in my cart",
            "show cart",
        )
    ):
        return "view_cart", "deterministic"

    # Update cart quantity
    if (
        re.search(r"\b(update|change|set)\b.*\b(quantity|qty)\b", lower)
        or re.search(r"\bquantity\s+(?:of\s+)?[a-z\s]+\s+to\s+\d+", lower)
    ):
        return "update_cart_quantity", "deterministic"

    # Add to cart ("Add this chair to my cart.", "Add two lamps.")
    if (
        any(p in lower for p in ("to my cart", "to the cart", "to cart"))
        and any(v in lower for v in ("add ", "put "))
    ) or re.match(
        r"^(?:please\s+)?add\s+(?:one|two|three|four|five|\d+|a|an|this|that|the)\b",
        lower,
    ):
        return "add_to_cart", "deterministic"

    # Remove from cart (explicit cart reference OR active cart context)
    if re.search(r"\b(remove|delete|drop)\b.*\bfrom\b.*\bcart\b", lower):
        return "remove_from_cart", "deterministic"
    if has_cart_context and re.match(
        r"^(?:please\s+)?(?:remove|delete|drop)\s+(?:the\s+)?[a-z0-9\s]+$",
        normalized,
    ):
        return "remove_from_cart", "deterministic"

    # Explicit basket budget check without adding new products
    if (
        any(
            phrase in lower
            for phrase in (
                "remaining budget",
                "how much money",
                "money will i have left",
                "how much left",
                "what is my total",
                "tell me the total",
            )
        )
        and not any(k in lower for k in ("find ", "search ", "show me ", "buy "))
    ):
        return "budget_inquiry", "deterministic"

    # Budget re-evaluation over existing items ("Can I get all these products under ₹8,000?")
    if has_previous_items and re.search(
        r"(all these|these products|those items|everything).{0,25}under\s*[₹rs.\s]*[\d,]+",
        lower,
    ):
        return "shopping_request", "deterministic"

    # Phase 11 price-history / freshness / stock verification inquiries
    if any(
        phrase in lower
        for phrase in (
            "price history",
            "price drop",
            "price change",
            "previous price",
            "price fresh",
            "is this price live",
            "price trend",
        )
    ):
        return "price_history_inquiry", "deterministic"

    if any(
        phrase in lower
        for phrase in (
            "check stock",
            "verify availability",
            "is it in stock",
            "stock availability",
        )
    ):
        return "availability_verification", "deterministic"

    if any(
        phrase in lower
        for phrase in (
            "compare ",
            "comparison",
            "difference between",
            "which is better",
        )
    ):
        return "comparison_request", "deterministic"

    # Phase 10 explainable recommendation & grounded explanation intents
    if any(
        phrase in lower
        for phrase in (
            "why are you recommending",
            "why recommend",
            "why this product",
            "why should i buy",
            "explain this product",
            "explain why",
        )
    ):
        return "explain_recommendation", "deterministic"

    if any(
        phrase in lower
        for phrase in (
            "recommend",
            "suggest ",
            "long working hours",
            "for programming",
            "which chair is better",
            "better for studying",
            "alternative to this",
            "similar to this",
            "previous shopping preferences",
            "fit my preferences",
            "good camera and battery",
        )
    ):
        return "recommendation_request", "deterministic"

    if any(
        phrase in lower
        for phrase in (
            "replace ",
            "swap ",
            "change the ",
            "remove the ",
            "drop the ",
        )
    ):
        return "replace_item", "deterministic"

    if any(
        phrase in lower
        for phrase in (
            "cheaper",
            "more affordable",
            "less expensive",
            "lower price",
            "lower cost",
            "budget alternative",
        )
    ):
        return "cheaper_alternatives", "deterministic"

    if (
        (" and " in lower or "," in lower)
        and any(k in lower for k in ("chair", "table", "lamp", "desk", "laptop", "under"))
    ) or any(
        phrase in lower
        for phrase in ("furnish", "home office", "new bedroom", "small apartment")
    ):
        return "shopping_request", "deterministic"

    if any(
        phrase in lower
        for phrase in (
            "search for ",
            "find ",
            "show me ",
            "only show ",
            "looking for ",
        )
    ):
        return "product_search", "deterministic"

    return "ambiguous", "gemini_pending"


def run_intent_agent(
    state: AgentGraphState,
    *,
    gemini_service: Optional[Any] = None,
) -> Dict[str, Any]:
    """Classify the user's intent while preserving cost-effective deterministic routing."""
    base = enter_node(state, "intent_agent")
    previous_req = state.get("previous_requirements") or {}
    has_prev_items = bool(previous_req.get("items"))
    has_pending_checkout = bool(previous_req.get("pending_checkout"))
    has_cart_context = bool(previous_req.get("has_cart_context"))

    intent, intent_source = classify_intent_deterministic(
        state.get("original_message", ""),
        has_previous_items=has_prev_items,
        has_pending_checkout=has_pending_checkout,
        has_cart_context=has_cart_context,
    )

    complete_node(
        "intent_agent",
        summary=f"intent={intent} source={intent_source}",
    )
    return {
        **base,
        "intent": intent,
        "intent_source": intent_source,
    }
