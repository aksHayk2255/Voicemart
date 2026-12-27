"""Requirement Agent: Gemini NLU extraction, deterministic context merge, and clarification check."""

import re
from decimal import Decimal
from typing import Any, Dict, List, Optional

from app.agents.nodes import append_error, complete_node, enter_node
from app.agents.state import AgentGraphState
from app.core.exceptions import AppException
from app.schemas.assistant import (
    ExtractedItemRequirement,
    GeminiExtractedRequirements,
)

_KNOWN_CATALOG_NOUNS = [
    ("chair", "Furniture"),
    ("table", "Furniture"),
    ("desk", "Furniture"),
    ("bookcase", "Furniture"),
    ("shelf", "Furniture"),
    ("laptop", "Electronics"),
    ("headphone", "Electronics"),
    ("keyboard", "Electronics"),
    ("mouse", "Electronics"),
    ("speaker", "Electronics"),
    ("lamp", "Lighting"),
    ("light", "Lighting"),
    ("kettle", "Home Appliances"),
    ("scale", "Home Appliances"),
    ("purifier", "Home Appliances"),
    ("cable", "Accessories"),
    ("stand", "Accessories"),
    ("sleeve", "Accessories"),
]

_KNOWN_BRANDS = [
    "ASUS",
    "Lenovo",
    "Acer",
    "HP",
    "Dell",
    "GreenSoul",
    "UrbanLadder",
    "Wakefit",
    "Nilkamal",
    "Featherlite",
    "Philips",
    "Wipro",
    "Syska",
    "Havells",
]


def _extract_budget(lower: str) -> Optional[Decimal]:
    match = re.search(
        r"(?:under|below|within|budget(?:\s+of|\s+is)?|max(?:imum)?)\s*[₹rs.\s]*([\d,]+)",
        lower,
    )
    if not match:
        return None
    raw = match.group(1).replace(",", "")
    try:
        val = Decimal(raw)
        return val if val >= 0 else None
    except Exception:
        return None


def _extract_brand(message: str) -> Optional[str]:
    lower = message.lower()
    for brand in _KNOWN_BRANDS:
        if re.search(rf"\b{re.escape(brand.lower())}\b", lower):
            return brand
    return None


def deterministic_extract_requirements(
    message: str,
    *,
    intent_hint: str,
    previous_raw: Optional[Dict[str, Any]],
) -> GeminiExtractedRequirements:
    """Deterministic fallback parser used for explicit offline fallback or trivial commands."""
    lower = message.strip().lower()
    budget = _extract_budget(lower)
    brand = _extract_brand(message)

    # Check if user explicitly asks to remove a slot item
    remove_match = re.search(r"(?:remove|drop)\s+(?:the\s+)?([a-z0-9\s]+)", lower)
    if remove_match and previous_raw and previous_raw.get("items"):
        target = remove_match.group(1).strip()
        prev = GeminiExtractedRequirements.model_validate(previous_raw)
        kept = [
            item
            for item in prev.items
            if target not in item.query.lower() and item.query.lower() not in target
        ]
        return prev.model_copy(
            update={
                "intent": "shopping_request",
                "message": f"Updated your shopping list without {target}.",
                "items": kept,
                "budget": budget if budget is not None else prev.budget,
                "requires_clarification": len(kept) == 0,
                "clarification_question": (
                    "Your shopping list is now empty. What products would you like to search for?"
                    if len(kept) == 0
                    else None
                ),
            }
        )

    # Pure budget inquiry over existing session items
    if intent_hint == "budget_inquiry":
        return GeminiExtractedRequirements(
            intent="budget_inquiry",
            message="Checking total cost and remaining budget for your current items.",
            budget=budget,
            preferred_brand=brand,
            items=[],
        )

    if intent_hint == "general_help":
        return GeminiExtractedRequirements(
            intent="general_help",
            message=(
                "I can help you search VoiceMart products, compare specs and prices, "
                "plan multi-item shopping within an INR budget, and find affordable alternatives."
            ),
            items=[],
        )

    # Ambiguous furnishing / room setup without clear items -> ask clarification
    if any(
        phrase in lower
        for phrase in ("furnishing my new bedroom", "small apartment", "home office")
    ) and not any(noun in lower for noun, _ in _KNOWN_CATALOG_NOUNS):
        return GeminiExtractedRequirements(
            intent="clarification_needed",
            message="I can help plan that room setup once I know what items and budget you prefer.",
            budget=budget,
            requires_clarification=True,
            clarification_question=(
                "Which key items would you like to start with, such as a chair, table, or lamp, "
                "and what is your total INR budget?"
            ),
            items=[],
        )

    items: List[ExtractedItemRequirement] = []
    seen_queries: set[str] = set()
    for noun, cat in _KNOWN_CATALOG_NOUNS:
        if re.search(rf"\b{re.escape(noun)}s?\b", lower) and noun not in seen_queries:
            seen_queries.add(noun)
            items.append(
                ExtractedItemRequirement(
                    query=noun,
                    category=cat,
                    quantity=1,
                    brand=brand,
                    in_stock_only="available" in lower or "in stock" in lower,
                )
            )

    resolved_intent = intent_hint
    if resolved_intent == "ambiguous":
        if len(items) > 1:
            resolved_intent = "shopping_request"
        elif len(items) == 1 or brand is not None:
            resolved_intent = "product_search"
        else:
            resolved_intent = "clarification_needed"

    if not items and resolved_intent not in (
        "cheaper_alternatives",
        "replace_item",
        "budget_inquiry",
    ) and brand is None:
        return GeminiExtractedRequirements(
            intent="clarification_needed",
            message="Could you tell me which product or category you are looking for?",
            budget=budget,
            requires_clarification=True,
            clarification_question=(
                "Which product or category should I search for, and do you have an INR budget?"
            ),
            items=[],
        )

    return GeminiExtractedRequirements(
        intent=resolved_intent,  # type: ignore[arg-type]
        message="Processing your shopping requirements.",
        budget=budget,
        preferred_brand=brand,
        items=items,
        availability_required="available" in lower or "in stock" in lower,
    )


def merge_follow_up_context(
    extracted: GeminiExtractedRequirements,
    previous_raw: Optional[Dict[str, Any]],
    *,
    original_message: str,
) -> GeminiExtractedRequirements:
    """Carry forward active basket items, budget, and handle slot remove/replace turns."""
    if not previous_raw:
        return extracted

    try:
        prev = GeminiExtractedRequirements.model_validate(previous_raw)
    except Exception:
        return extracted

    lower = original_message.strip().lower()

    # Deterministic handling of "Remove the <slot>" if Gemini returned empty/partial removal
    remove_match = re.search(r"\b(?:remove|drop)\s+(?:the\s+)?([a-z0-9\s]+)", lower)
    if remove_match and prev.items:
        target = re.sub(r"[?.!,]+$", "", remove_match.group(1)).strip()
        kept = [
            item
            for item in prev.items
            if target not in item.query.lower() and item.query.lower() not in target
        ]
        if len(kept) < len(prev.items):
            return GeminiExtractedRequirements(
                intent="shopping_request" if kept else "clarification_needed",
                message=f"Removed {target} from your shopping plan.",
                budget=extracted.budget if extracted.budget is not None else prev.budget,
                currency=prev.currency,
                preferred_brand=prev.preferred_brand,
                items=kept,
                availability_required=prev.availability_required,
                requires_clarification=len(kept) == 0,
                clarification_question=(
                    "All items were removed. What would you like to shop for next?"
                    if len(kept) == 0
                    else None
                ),
            )

    is_follow_up_refinement = (
        len(extracted.items) == 0
        or extracted.intent
        in ("cheaper_alternatives", "replace_item", "budget_inquiry")
    )

    merged_budget = (
        extracted.budget
        if extracted.budget is not None
        else (prev.budget if is_follow_up_refinement else None)
    )
    merged_brand = (
        extracted.preferred_brand
        if extracted.preferred_brand is not None
        else (prev.preferred_brand if is_follow_up_refinement else None)
    )
    merged_avail = extracted.availability_required or (
        prev.availability_required if is_follow_up_refinement else False
    )
    merged_items = list(extracted.items)

    # Carry forward prior items on budget questions, brand filters, or cheaper requests
    if (
        len(merged_items) == 0
        and len(prev.items) > 0
        and extracted.intent
        in (
            "product_search",
            "shopping_request",
            "cheaper_alternatives",
            "replace_item",
            "budget_inquiry",
        )
    ):
        merged_items = [
            item.model_copy(
                update={
                    "brand": extracted.preferred_brand or item.brand,
                    "in_stock_only": item.in_stock_only or merged_avail,
                }
            )
            for item in prev.items
        ]
    elif extracted.intent == "replace_item" and len(merged_items) == 1 and len(prev.items) > 1:
        # Preserve multi-item basket while updating only the targeted slot
        replacement = merged_items[0]
        target = (replacement.target_slot or replacement.query).lower()
        updated_list: List[ExtractedItemRequirement] = []
        replaced = False
        for old_item in prev.items:
            if not replaced and (
                target in old_item.query.lower() or old_item.query.lower() in target
            ):
                updated_list.append(
                    replacement.model_copy(
                        update={"target_slot": old_item.query}
                    )
                )
                replaced = True
            else:
                updated_list.append(old_item)
        if not replaced:
            updated_list.append(replacement)
        merged_items = updated_list

    if extracted.preferred_brand:
        merged_items = [
            item.model_copy(update={"brand": item.brand or extracted.preferred_brand})
            for item in merged_items
        ]

    return extracted.model_copy(
        update={
            "budget": merged_budget,
            "preferred_brand": merged_brand,
            "availability_required": merged_avail,
            "items": merged_items,
        }
    )


def run_requirement_agent(
    state: AgentGraphState,
    *,
    gemini_service: Optional[Any] = None,
    allow_unavailable_fallback: bool = True,
    allow_missing_key_fallback: bool = False,
) -> Dict[str, Any]:
    """Extract and validate structured shopping requirements and clarification state."""
    base = enter_node(state, "requirement_agent")
    original_message = state.get("original_message", "")
    intent_hint = state.get("intent", "ambiguous")
    previous_raw = state.get("previous_requirements")

    # Fast deterministic short-circuits to save Gemini quota on zero-ambiguity turns
    lower = original_message.strip().lower()
    is_trivial_remove = bool(
        re.search(r"^\s*(?:please\s+)?(?:remove|drop)\s+the\s+[a-z0-9\s]+[.!?]*$", lower)
        and previous_raw
        and previous_raw.get("items")
    )
    is_pure_help = intent_hint == "general_help"

    extracted: Optional[GeminiExtractedRequirements] = None
    errors = list(state.get("errors") or [])
    fallback_reason = state.get("fallback_reason")

    if is_pure_help or is_trivial_remove or gemini_service is None:
        extracted = deterministic_extract_requirements(
            original_message,
            intent_hint=intent_hint,
            previous_raw=previous_raw,
        )
        if gemini_service is None and not (is_pure_help or is_trivial_remove):
            fallback_reason = fallback_reason or "gemini_unavailable"
    else:
        try:
            extracted = gemini_service.extract_shopping_requirements(
                user_message=original_message,
                history=state.get("conversation_history") or [],
                active_requirements=previous_raw,
                language=state.get("language", "en-IN"),
            )
        except AppException as exc:
            should_fallback = (
                (exc.error_code == "gemini_unavailable" and allow_unavailable_fallback)
                or (exc.error_code == "gemini_not_configured" and allow_missing_key_fallback)
            )
            if not should_fallback:
                raise
            errors = append_error(state, code=exc.error_code, message=exc.message)
            fallback_reason = exc.error_code
            extracted = deterministic_extract_requirements(
                original_message,
                intent_hint=intent_hint,
                previous_raw=previous_raw,
            )

    normalized = merge_follow_up_context(
        extracted,
        previous_raw,
        original_message=original_message,
    )

    clarification_required = bool(
        normalized.requires_clarification and len(normalized.items) == 0
    )
    clarification_question = (
        (normalized.clarification_question or normalized.message)
        if clarification_required
        else None
    )

    # Preserve clarification when a budget inquiry has no prior basket to calculate on
    if (
        normalized.intent == "budget_inquiry"
        and len(normalized.items) == 0
        and not clarification_required
    ):
        clarification_required = True
        clarification_question = (
            "You do not have active items selected yet. Ask for a product or shopping plan first."
        )

    final_intent = normalized.intent
    complete_node(
        "requirement_agent",
        summary=f"intent={final_intent} items={len(normalized.items)} clarify={clarification_required}",
    )

    return {
        **base,
        "intent": final_intent,
        "shopping_requirements": normalized.model_dump(mode="json"),
        "budget": str(normalized.budget) if normalized.budget is not None else None,
        "currency": normalized.currency,
        "clarification_required": clarification_required,
        "clarification_question": clarification_question,
        "errors": errors,
        "fallback_reason": fallback_reason,
    }
