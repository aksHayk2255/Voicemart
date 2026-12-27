"""Comparison Agent: deterministic side-by-side comparison of real PostgreSQL candidates."""

from typing import Any, Dict, List

from app.agents.nodes import complete_node, enter_node, to_decimal
from app.agents.state import AgentGraphState
from app.integrations.catalog.enrichment import CATEGORY_SPEC_SCHEMAS


def _extract_specs(product: Dict[str, Any]) -> Dict[str, str]:
    attrs = product.get("attributes")
    if isinstance(attrs, dict) and isinstance(attrs.get("specifications"), dict):
        return {
            str(k): str(v)
            for k, v in attrs["specifications"].items()
            if v is not None and str(v).strip()
        }
    return {}


def _extract_features(product: Dict[str, Any]) -> List[str]:
    attrs = product.get("attributes")
    if isinstance(attrs, dict) and isinstance(attrs.get("features"), list):
        return [str(f) for f in attrs["features"] if str(f).strip()]
    return []


def _missing_specs_for(product: Dict[str, Any], specs: Dict[str, str]) -> List[str]:
    attrs = product.get("attributes")
    if isinstance(attrs, dict) and isinstance(attrs.get("missing_specifications"), list):
        return [str(m) for m in attrs["missing_specifications"]]
    category = product.get("category")
    cat_name = category.get("name") if isinstance(category, dict) else None
    schema = CATEGORY_SPEC_SCHEMAS.get(cat_name or "", ("Material", "Dimensions", "Weight", "Warranty"))
    return [field for field in schema if field not in specs]


def run_comparison_agent(state: AgentGraphState) -> Dict[str, Any]:
    """Compare retrieved database candidates across price, brand, stock, and specs."""
    base = enter_node(state, "comparison_agent")
    candidates_map = state.get("product_candidates") or {}
    selected = state.get("selected_products") or []
    budget_raw = state.get("budget")
    budget_dec = to_decimal(budget_raw) if budget_raw is not None else None

    selected_by_slot = {
        str(entry.get("slot_key")): entry.get("product")
        for entry in selected
        if isinstance(entry, dict)
    }

    comparisons: List[Dict[str, Any]] = []
    for slot_key, candidates in candidates_map.items():
        if not candidates:
            comparisons.append(
                {
                    "slot_key": slot_key,
                    "candidate_count": 0,
                    "summary": "No matching products found in the database for this item.",
                }
            )
            continue

        sorted_by_price = sorted(
            candidates,
            key=lambda c: to_decimal(c.get("effective_price")),
        )
        cheapest = sorted_by_price[0]
        priciest = sorted_by_price[-1]
        chosen = selected_by_slot.get(slot_key) or sorted_by_price[0]

        specs = _extract_specs(chosen)
        spec_note = (
            ", ".join(f"{k}: {v}" for k, v in list(specs.items())[:3])
            if specs
            else "Specifications unavailable in database"
        )

        regular_p = to_decimal(chosen.get("price"))
        effective_p = to_decimal(chosen.get("effective_price"))
        discount_savings = regular_p - effective_p if effective_p < regular_p else None
        price_spread = to_decimal(priciest.get("effective_price")) - to_decimal(
            cheapest.get("effective_price")
        )

        # Build side-by-side matrix for top 3 candidates in this slot
        matrix_spec_keys: List[str] = []
        side_by_side_items: List[Dict[str, Any]] = []
        for cand in sorted_by_price[:3]:
            c_specs = _extract_specs(cand)
            for key in c_specs:
                if key not in matrix_spec_keys:
                    matrix_spec_keys.append(key)
            c_reg = to_decimal(cand.get("price"))
            c_eff = to_decimal(cand.get("effective_price"))
            c_disc = c_reg - c_eff if c_eff < c_reg else None
            c_missing = _missing_specs_for(cand, c_specs)
            limitations: List[str] = []
            if not cand.get("is_available"):
                limitations.append("Out of stock")
            if c_missing:
                limitations.append(f"Missing specs: {', '.join(c_missing[:3])}")
            side_by_side_items.append(
                {
                    "id": cand.get("id"),
                    "name": cand.get("name"),
                    "brand": cand.get("brand") or "Unbranded",
                    "effective_price": str(c_eff),
                    "discount_savings": str(c_disc) if c_disc is not None else "0.00",
                    "is_available": bool(cand.get("is_available")),
                    "stock_quantity": int(cand.get("stock_quantity") or 0),
                    "budget_fit": (
                        ("within_budget" if c_eff <= budget_dec else "over_budget")
                        if budget_dec is not None
                        else None
                    ),
                    "specifications": c_specs,
                    "missing_specifications": c_missing,
                    "features": _extract_features(cand),
                    "known_limitations": limitations,
                }
            )

        comparisons.append(
            {
                "slot_key": slot_key,
                "candidate_count": len(candidates),
                "selected_name": chosen.get("name"),
                "selected_brand": chosen.get("brand") or "Unbranded",
                "effective_price": str(effective_p),
                "discount_savings": (
                    str(discount_savings) if discount_savings is not None else None
                ),
                "is_available": bool(chosen.get("is_available")),
                "specifications": specs if specs else None,
                "specifications_note": spec_note,
                "missing_specifications": _missing_specs_for(chosen, specs),
                "cheapest_alternative": {
                    "id": cheapest.get("id"),
                    "name": cheapest.get("name"),
                    "brand": cheapest.get("brand"),
                    "effective_price": str(cheapest.get("effective_price")),
                    "is_available": bool(cheapest.get("is_available")),
                },
                "price_spread_inr": str(price_spread),
                "side_by_side_matrix": {
                    "spec_keys": matrix_spec_keys,
                    "items": side_by_side_items,
                },
            }
        )

    complete_node(
        "comparison_agent",
        summary=f"compared_slots={len(comparisons)}",
    )
    return {
        **base,
        "comparison_results": comparisons,
    }
