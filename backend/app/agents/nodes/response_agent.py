"""Response Agent: Gemini-grounded spoken response with deterministic fallback formatter."""

from decimal import Decimal
from typing import Any, Dict, List, Optional

from app.agents.nodes import append_error, complete_node, enter_node, to_decimal
from app.agents.state import AgentGraphState
from app.core.exceptions import AppException
from app.schemas.assistant import GeminiExtractedRequirements
from app.schemas.product import ProductRead


def deterministic_response_formatter(state: AgentGraphState) -> str:
    """Build an accurate, TalkBack-friendly summary purely from PostgreSQL and Decimal state."""
    errors = state.get("errors") or []
    if any(e.get("code") == "database_unavailable" for e in errors):
        return (
            "I could not reach the product catalog database right now, "
            "so I cannot verify live products or prices. Please try again shortly."
        )

    if state.get("clarification_required"):
        return state.get("clarification_question") or (
            "Could you tell me which products and INR budget you want to look for?"
        )

    intent = state.get("intent", "product_search")
    price_intel = state.get("price_intelligence") or {}
    if price_intel.get("reply"):
        return str(price_intel["reply"])

    req_data = state.get("shopping_requirements") or {}
    if intent == "general_help":
        return req_data.get("message") or (
            "I can search products, compare options, check availability, and plan your INR budget."
        )

    selected = state.get("selected_products") or []
    candidates_map = state.get("product_candidates") or {}
    budget_info = state.get("budget_analysis") or {}
    recommendations = state.get("recommendations") or []
    explanations = state.get("explanations") or []
    notices = state.get("knowledge_notices") or []

    if intent in ("recommendation_request", "explain_recommendation"):
        if not recommendations:
            if notices:
                return notices[0]
            return (
                "No matching products in the VoiceMart catalog satisfied your recommendation criteria."
            )
        top_exp = explanations[0] if explanations else None
        top_rec = recommendations[0]
        count = len(recommendations)
        lead_name = top_rec.get("product_name") or (top_rec.get("recommended_product") or {}).get("name")
        lead_price = top_rec.get("current_price") or (top_rec.get("recommended_product") or {}).get("effective_price")
        lead_avail = top_rec.get("availability") or "In Stock"
        missing = top_rec.get("missing_specifications") or (
            top_exp.get("missing_specifications") if top_exp else []
        )
        missing_note = (
            f" Detailed {', '.join(missing[:2])} specifications are unavailable."
            if missing
            else ""
        )
        budget_note = ""
        if budget_info.get("budget") is not None:
            budget_note = (
                " It matches your budget."
                if budget_info.get("is_feasible", True)
                else f" Exceeds your budget by ₹{budget_info.get('overrun_amount')}."
            )
        if intent == "explain_recommendation" and top_exp:
            return str(top_exp.get("summary") or top_rec.get("reason") or "")
        return (
            f"I found {count} matching {'product' if count == 1 else 'products'}. "
            f"The top recommendation is {lead_name} priced at ₹{lead_price} ({lead_avail})."
            f"{budget_note}{missing_note} {top_rec.get('reason', '')}"
        ).strip()

    if not selected:
        return (
            "No matching products were found in the VoiceMart catalog for your request. "
            "Try a different search term or increase your price limit."
        )

    # For single-item search/comparison when multiple options exist, mention count + lead item
    if len(selected) == 1 and intent in ("product_search", "comparison_request", "cheaper_alternatives"):
        slot_key = str(selected[0].get("slot_key", ""))
        pool = candidates_map.get(slot_key) or [selected[0].get("product")]
        top = selected[0].get("product") or {}
        brand = f"{top.get('brand')} " if top.get("brand") else ""
        avail = "in stock" if top.get("is_available") else "out of stock"
        price_str = str(top.get("effective_price") or top.get("price") or "0")
        count_note = f"Found {len(pool)} matching {'product' if len(pool) == 1 else 'products'}. "
        lead = f"Top option: {brand}{top.get('name')} at ₹{price_str} ({avail})."
        budget_note = ""
        if budget_info.get("remaining_budget") is not None:
            if budget_info.get("is_feasible", True):
                budget_note = f" Remaining budget: ₹{budget_info['remaining_budget']}."
            else:
                budget_note = f" Exceeds your budget by ₹{budget_info['overrun_amount']}."
        return f"{count_note}{lead}{budget_note}"

    item_parts: List[str] = []
    for entry in selected:
        prod = entry.get("product") or {}
        qty = int(entry.get("quantity") or 1)
        qty_prefix = f"{qty}x " if qty > 1 else ""
        item_parts.append(
            f"{qty_prefix}{prod.get('name')} (₹{prod.get('effective_price')})"
        )

    summary = "Selected from catalog: " + ", ".join(item_parts) + "."
    if budget_info.get("total_cost") is not None:
        summary += f" Total: ₹{budget_info['total_cost']}."
    if budget_info.get("budget") is not None and budget_info.get("remaining_budget") is not None:
        if budget_info.get("is_feasible", True):
            summary += f" Remaining budget: ₹{budget_info['remaining_budget']}."
        else:
            summary += (
                f" This exceeds your ₹{budget_info['budget']} budget "
                f"by ₹{budget_info['overrun_amount']}."
            )
    if recommendations:
        summary += " " + recommendations[-1].get("reason", "")
    return summary


def _collect_grounded_products_for_gemini(state: AgentGraphState) -> List[ProductRead]:
    """Collect deduplicated authoritative ProductRead models for Gemini prose grounding."""
    seen: set[str] = set()
    products: List[ProductRead] = []

    for entry in state.get("selected_products") or []:
        prod_dict = entry.get("product")
        if isinstance(prod_dict, dict) and str(prod_dict.get("id")) not in seen:
            seen.add(str(prod_dict.get("id")))
            products.append(ProductRead.model_validate(prod_dict))

    for slot_list in (state.get("product_candidates") or {}).values():
        for prod_dict in slot_list:
            if len(products) >= 10:
                break
            if isinstance(prod_dict, dict) and str(prod_dict.get("id")) not in seen:
                seen.add(str(prod_dict.get("id")))
                products.append(ProductRead.model_validate(prod_dict))

    return products


def run_response_agent(
    state: AgentGraphState,
    *,
    gemini_service: Optional[Any] = None,
) -> Dict[str, Any]:
    """Generate final accessible response via Gemini when healthy, or deterministic formatter."""
    base = enter_node(state, "response_agent")
    errors = list(state.get("errors") or [])
    fallback_reason = state.get("fallback_reason")

    if any(e.get("code") == "database_unavailable" for e in errors):
        text = deterministic_response_formatter(state)
        complete_node("response_agent", summary="source=deterministic_fallback (db_error)")
        return {
            **base,
            "final_response": text,
            "response_source": "deterministic_fallback",
            "fallback_reason": fallback_reason or "database_unavailable",
        }

    cart_action = state.get("cart_action_result") or {}
    if cart_action.get("reply"):
        text = str(cart_action["reply"])
        source = "deterministic_fallback" if fallback_reason else "gemini"
        complete_node("response_agent", summary=f"cart_order source={source}")
        return {
            **base,
            "final_response": text,
            "response_source": source,
            "fallback_reason": fallback_reason,
        }

    price_intel = state.get("price_intelligence") or {}
    if price_intel.get("reply"):
        text = str(price_intel["reply"])
        complete_node("response_agent", summary="catalog_intelligence source=deterministic_fallback")
        return {
            **base,
            "final_response": text,
            "response_source": "deterministic_fallback",
            "fallback_reason": fallback_reason or "authoritative_database_lookup",
        }

    if state.get("clarification_required"):
        text = state.get("clarification_question") or deterministic_response_formatter(state)
        source = "deterministic_fallback" if fallback_reason else "gemini"
        complete_node("response_agent", summary=f"clarification source={source}")
        return {
            **base,
            "final_response": text,
            "response_source": source,
            "fallback_reason": fallback_reason,
        }

    intent = state.get("intent", "product_search")
    req_dict = state.get("shopping_requirements") or {}
    if intent in ("general_help", "unsupported") and not state.get("selected_products"):
        text = req_dict.get("message") or deterministic_response_formatter(state)
        source = "deterministic_fallback" if fallback_reason else "gemini"
        complete_node("response_agent", summary=f"direct_reply source={source}")
        return {
            **base,
            "final_response": text,
            "response_source": source,
            "fallback_reason": fallback_reason,
        }

    # If RequirementAgent already fell back from Gemini, stay deterministic transparently
    if fallback_reason is not None or gemini_service is None:
        text = deterministic_response_formatter(state)
        reason = fallback_reason or "gemini_unavailable"
        complete_node("response_agent", summary=f"source=deterministic_fallback reason={reason}")
        return {
            **base,
            "final_response": text,
            "response_source": "deterministic_fallback",
            "fallback_reason": reason,
        }

    try:
        if intent in ("recommendation_request", "explain_recommendation"):
            explanations = state.get("explanations") or []
            notices = state.get("knowledge_notices") or []
            if not explanations:
                text = deterministic_response_formatter(state)
                complete_node("response_agent", summary="rag_empty source=deterministic_fallback")
                return {
                    **base,
                    "final_response": text,
                    "response_source": "deterministic_fallback",
                    "fallback_reason": fallback_reason,
                }
            text = gemini_service.compose_recommendation_explanation(
                user_query=state.get("original_message", ""),
                language=state.get("language", "en-IN"),
                recommendations_payload=[
                    {
                        "name": ex.get("product_name"),
                        "price_inr": ex.get("current_price"),
                        "availability": ex.get("availability"),
                        "specifications": ex.get("relevant_specifications"),
                        "missing_specifications": ex.get("missing_specifications"),
                        "limitations": ex.get("known_limitations"),
                        "untrusted_evidence_snippets": [
                            s.get("snippet") for s in (ex.get("sources") or [])
                        ],
                    }
                    for ex in explanations
                ],
                general_notices=notices,
            )
            complete_node("response_agent", summary="rag_explanation source=gemini")
            return {
                **base,
                "final_response": text,
                "response_source": "gemini",
                "fallback_reason": None,
            }

        requirements = GeminiExtractedRequirements.model_validate(req_dict)
        grounded_products = _collect_grounded_products_for_gemini(state)
        budget_info = state.get("budget_analysis") or {}
        est_total: Optional[Decimal] = (
            to_decimal(budget_info["total_cost"])
            if budget_info.get("total_cost") is not None
            else None
        )
        rem_budget: Optional[Decimal] = (
            to_decimal(budget_info["remaining_budget"])
            if budget_info.get("remaining_budget") is not None
            else None
        )

        text = gemini_service.compose_grounded_response(
            user_message=state.get("original_message", ""),
            language=state.get("language", "en-IN"),
            requirements=requirements,
            grounded_products=grounded_products,
            estimated_matched_total=est_total,
            remaining_budget=rem_budget,
        )
        complete_node("response_agent", summary="source=gemini")
        return {
            **base,
            "final_response": text,
            "response_source": "gemini",
            "fallback_reason": None,
        }
    except AppException as exc:
        # Once DB products and Decimal calculations are already ready, fall back cleanly
        # instead of losing grounded catalog results if Gemini summary fails.
        errors = append_error(state, code=exc.error_code, message=exc.message)
        fallback_text = deterministic_response_formatter(state)
        complete_node(
            "response_agent",
            summary=f"source=deterministic_fallback reason={exc.error_code}",
        )
        return {
            **base,
            "errors": errors,
            "final_response": fallback_text,
            "response_source": "deterministic_fallback",
            "fallback_reason": exc.error_code,
        }
