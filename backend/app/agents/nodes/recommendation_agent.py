"""Recommendation Agent: proposes and applies real DB alternatives within budget."""

from decimal import Decimal
from typing import Any, Dict, List, Optional, Tuple
import uuid

from sqlalchemy.orm import Session

from app.agents.nodes import complete_node, enter_node, to_decimal
from app.agents.state import AgentGraphState
from app.schemas.product import ProductRead
from app.services.personalization_service import (
    get_recommendation_preferences,
    score_preference_alignment,
)


def _run_rag_recommendation_ranking(
    state: AgentGraphState,
    *,
    db: Optional[Session],
) -> Dict[str, Any]:
    """Rank grounded RAG matches using budget constraints, availability, and saved preferences."""
    base = enter_node(state, "recommendation_agent")
    rag_results = list(state.get("rag_results") or [])
    budget_raw = state.get("budget")
    budget = to_decimal(budget_raw) if budget_raw is not None else None
    query = state.get("original_message", "")

    prefs = None
    user_id_raw = state.get("user_id")
    if db is not None and user_id_raw:
        try:
            prefs = get_recommendation_preferences(db, user_id=uuid.UUID(str(user_id_raw)))
        except Exception:
            prefs = None

    ranked: List[Tuple[float, Dict[str, Any], List[str]]] = []
    over_budget: List[Dict[str, Any]] = []

    for entry in rag_results:
        prod = entry.get("product") or {}
        if not prod:
            continue
        eff_price = to_decimal(prod.get("effective_price") or prod.get("price"))
        if budget is not None and eff_price > budget:
            over_budget.append(prod)
            continue
        base_score = float(entry.get("score") or 0.0)
        if prod.get("is_available"):
            base_score += 0.25
        pref_notes: List[str] = []
        if prefs is not None and prefs.personalization_enabled:
            try:
                prod_model = ProductRead.model_validate(prod)
                boost, pref_notes = score_preference_alignment(prefs, prod_model)
                base_score += boost
            except Exception:
                pass
        ranked.append((base_score, entry, pref_notes))

    ranked.sort(key=lambda row: row[0], reverse=True)

    recommendations: List[Dict[str, Any]] = []
    selected_products: List[Dict[str, Any]] = []
    for idx, (score_val, entry, pref_notes) in enumerate(ranked[:5]):
        prod = entry.get("product") or {}
        verified_specs = entry.get("verified_specifications") or {}
        missing_specs = entry.get("missing_specifications") or []
        evidence_list = entry.get("evidence") or []

        limitations: List[str] = []
        sources: List[Dict[str, Any]] = [
            {
                "title": prod.get("name"),
                "source": f"PostgreSQL Catalog ({prod.get('sku', 'SKU')})",
                "source_type": "verified_catalog",
                "snippet": f"Price ₹{prod.get('effective_price')}, {prod.get('availability_status')}.",
            }
        ]
        for ev in evidence_list:
            for lim in ev.get("limitations") or []:
                if lim not in limitations:
                    limitations.append(lim)
            if ev.get("source_type") != "verified_catalog":
                sources.append(
                    {
                        "title": ev.get("title"),
                        "source": ev.get("source"),
                        "source_type": ev.get("source_type"),
                        "snippet": ev.get("snippet"),
                    }
                )
        if missing_specs:
            limitations.append(f"Unavailable specs: {', '.join(missing_specs)}.")

        reasons: List[str] = [f"Matched '{query}' via {entry.get('retrieval_source', 'rag')}"]
        if budget is not None:
            reasons.append(f"fits within ₹{budget} budget")
        if pref_notes:
            reasons.extend(pref_notes[:2])
        reason_str = "; ".join(reasons) + "."

        alt_prods = [
            r_entry.get("product")
            for _, r_entry, _ in ranked
            if (r_entry.get("product") or {}).get("id") != prod.get("id")
        ][:3]
        if not alt_prods and over_budget:
            alt_prods = over_budget[:2]

        recommendations.append(
            {
                "slot_key": "rag_primary",
                "slot_query": query,
                "product_id": prod.get("id"),
                "product_name": prod.get("name"),
                "current_price": str(prod.get("effective_price") or prod.get("price")),
                "availability": prod.get("availability_status"),
                "relevant_specifications": verified_specs,
                "missing_specifications": missing_specs,
                "known_limitations": limitations,
                "alternatives": alt_prods,
                "sources": sources,
                "confidence": entry.get("confidence", "medium"),
                "similarity_score": round(score_val, 4),
                "recommended_product": prod,
                "reason": reason_str,
            }
        )
        if idx == 0:
            selected_products.append(
                {
                    "slot_key": "rag_primary",
                    "slot_query": query,
                    "quantity": 1,
                    "product": prod,
                }
            )

    complete_node(
        "recommendation_agent",
        summary=f"rag_recommendations={len(recommendations)}",
    )
    return {
        **base,
        "selected_products": selected_products or state.get("selected_products") or [],
        "recommendations": recommendations,
    }


def run_recommendation_agent(
    state: AgentGraphState,
    *,
    db: Optional[Session] = None,
) -> Dict[str, Any]:
    """Recommend lower-cost/in-stock Phase 8 swaps OR explainable Phase 10 RAG picks."""
    if state.get("intent") in ("recommendation_request", "explain_recommendation") and state.get("rag_results") is not None:
        return _run_rag_recommendation_ranking(state, db=db)

    base = enter_node(state, "recommendation_agent")
    selected = [dict(entry) for entry in (state.get("selected_products") or [])]
    candidates_map = state.get("product_candidates") or {}
    budget_analysis = state.get("budget_analysis") or {}
    recommendations = list(state.get("recommendations") or [])

    revaluation_count = int(state.get("budget_revaluation_count") or 0) + 1
    budget_raw = state.get("budget")
    budget = to_decimal(budget_raw) if budget_raw is not None else None
    current_total = to_decimal(budget_analysis.get("total_cost"))

    # Step 1: Replace out-of-stock selections if in-stock DB alternatives exist
    for idx, entry in enumerate(selected):
        prod = entry.get("product") or {}
        if prod.get("is_available"):
            continue
        slot_key = str(entry.get("slot_key", ""))
        alts = [
            c
            for c in (candidates_map.get(slot_key) or [])
            if c.get("is_available") and str(c.get("id")) != str(prod.get("id"))
        ]
        if not alts:
            continue
        alts.sort(key=lambda c: to_decimal(c.get("effective_price")))
        replacement = alts[0]
        qty = max(1, int(entry.get("quantity") or 1))
        old_price = to_decimal(prod.get("effective_price")) * qty
        new_price = to_decimal(replacement.get("effective_price")) * qty
        current_total = current_total - old_price + new_price
        selected[idx] = {**entry, "product": replacement}
        recommendations.append(
            {
                "slot_key": slot_key,
                "slot_query": entry.get("slot_query"),
                "original_product_name": prod.get("name"),
                "original_price": str(prod.get("effective_price")),
                "recommended_product": replacement,
                "savings_inr": str(old_price - new_price),
                "reason": (
                    f"{prod.get('name')} was out of stock, so {replacement.get('name')} "
                    f"(₹{replacement.get('effective_price')}) was selected instead."
                ),
            }
        )

    # Step 2: If over budget, perform greedy cost-saving swaps across slots using DB candidates
    if budget is not None and current_total > budget:
        swap_options: List[Tuple[Decimal, int, Dict[str, Any]]] = []
        for idx, entry in enumerate(selected):
            prod = entry.get("product") or {}
            slot_key = str(entry.get("slot_key", ""))
            qty = max(1, int(entry.get("quantity") or 1))
            curr_line = to_decimal(prod.get("effective_price")) * qty

            alts = [
                c
                for c in (candidates_map.get(slot_key) or [])
                if c.get("is_available")
                and str(c.get("id")) != str(prod.get("id"))
                and to_decimal(c.get("effective_price")) * qty < curr_line
            ]
            if not alts:
                continue
            alts.sort(key=lambda c: to_decimal(c.get("effective_price")))
            cheapest = alts[0]
            savings = curr_line - (to_decimal(cheapest.get("effective_price")) * qty)
            swap_options.append((savings, idx, cheapest))

        # Apply largest-savings swaps first until budget is satisfied or no swaps remain
        swap_options.sort(key=lambda row: row[0], reverse=True)
        for savings, idx, replacement in swap_options:
            if current_total <= budget:
                break
            entry = selected[idx]
            old_prod = entry.get("product") or {}
            selected[idx] = {**entry, "product": replacement}
            current_total -= savings
            recommendations.append(
                {
                    "slot_key": entry.get("slot_key"),
                    "slot_query": entry.get("slot_query"),
                    "original_product_name": old_prod.get("name"),
                    "original_price": str(old_prod.get("effective_price")),
                    "recommended_product": replacement,
                    "savings_inr": str(savings),
                    "reason": (
                        f"Replaced {old_prod.get('name')} (₹{old_prod.get('effective_price')}) "
                        f"with {replacement.get('name')} (₹{replacement.get('effective_price')}) "
                        f"to save ₹{savings} toward your ₹{budget} budget."
                    ),
                }
            )

    complete_node(
        "recommendation_agent",
        summary=f"recommendations={len(recommendations)} reval={revaluation_count}",
    )
    return {
        **base,
        "selected_products": selected,
        "recommendations": recommendations,
        "budget_revaluation_count": revaluation_count,
    }
