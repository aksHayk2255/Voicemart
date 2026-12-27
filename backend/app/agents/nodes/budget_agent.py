"""Budget Agent: deterministic Decimal arithmetic for totals, overruns, and optimization."""

from decimal import Decimal
from typing import Any, Dict, List, Optional

from app.agents.nodes import complete_node, enter_node, to_decimal
from app.agents.state import AgentGraphState


def run_budget_agent(state: AgentGraphState) -> Dict[str, Any]:
    """Calculate exact bundle cost, remaining budget, overrun, and saving opportunities."""
    base = enter_node(state, "budget_agent")
    selected = state.get("selected_products") or []
    candidates_map = state.get("product_candidates") or {}

    raw_budget = state.get("budget")
    budget: Optional[Decimal] = (
        to_decimal(raw_budget) if raw_budget is not None else None
    )

    line_items: List[Dict[str, Any]] = []
    total_cost = Decimal("0.00")
    has_out_of_stock_with_alt = False
    cheaper_swaps_available = False

    for entry in selected:
        prod = entry.get("product") or {}
        slot_key = str(entry.get("slot_key", ""))
        slot_query = str(entry.get("slot_query", prod.get("name", "item")))
        qty = max(1, int(entry.get("quantity") or 1))
        unit_price = to_decimal(prod.get("effective_price"))
        line_total = unit_price * qty
        total_cost += line_total

        slot_candidates = candidates_map.get(slot_key) or []
        in_stock_alts = [
            c
            for c in slot_candidates
            if c.get("is_available") and str(c.get("id")) != str(prod.get("id"))
        ]
        if not prod.get("is_available") and in_stock_alts:
            has_out_of_stock_with_alt = True

        cheapest_alt_price: Optional[Decimal] = None
        if in_stock_alts:
            cheapest_alt_price = min(
                to_decimal(c.get("effective_price")) for c in in_stock_alts
            )
            if cheapest_alt_price < unit_price:
                cheaper_swaps_available = True

        potential_savings = (
            (unit_price - cheapest_alt_price) * qty
            if (cheapest_alt_price is not None and cheapest_alt_price < unit_price)
            else Decimal("0.00")
        )

        line_items.append(
            {
                "slot_key": slot_key,
                "slot_query": slot_query,
                "product_id": prod.get("id"),
                "product_name": prod.get("name"),
                "quantity": qty,
                "unit_price": str(unit_price),
                "line_total": str(line_total),
                "is_available": bool(prod.get("is_available")),
                "potential_savings": str(potential_savings),
            }
        )

    expensive_items = sorted(
        line_items,
        key=lambda item: to_decimal(item.get("line_total")),
        reverse=True,
    )

    remaining_budget: Optional[Decimal] = None
    overrun_amount = Decimal("0.00")
    is_feasible = True

    if budget is not None:
        remaining_budget = budget - total_cost
        if remaining_budget < Decimal("0.00"):
            is_feasible = False
            overrun_amount = -remaining_budget

    optimization_needed = bool(
        selected
        and (
            (not is_feasible and (cheaper_swaps_available or has_out_of_stock_with_alt))
            or has_out_of_stock_with_alt
        )
    )

    analysis: Dict[str, Any] = {
        "currency": state.get("currency", "INR"),
        "budget": str(budget) if budget is not None else None,
        "total_cost": str(total_cost) if line_items else None,
        "remaining_budget": str(remaining_budget) if remaining_budget is not None else None,
        "is_feasible": is_feasible,
        "overrun_amount": str(overrun_amount),
        "optimization_needed": optimization_needed,
        "cheaper_swaps_available": cheaper_swaps_available,
        "has_out_of_stock_with_alt": has_out_of_stock_with_alt,
        "expensive_items": expensive_items,
        "item_count": len(line_items),
    }

    complete_node(
        "budget_agent",
        summary=(
            f"total={analysis['total_cost']} budget={analysis['budget']} "
            f"feasible={is_feasible} optimize={optimization_needed}"
        ),
    )
    return {
        **base,
        "budget_analysis": analysis,
    }
