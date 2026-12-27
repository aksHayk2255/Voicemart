"""Assistant orchestration service backed by LangGraph StateGraph & PostgreSQL."""

import uuid
from decimal import Decimal
from typing import Any, Dict, List, Optional

from fastapi import status
from sqlalchemy import desc, select
from sqlalchemy.orm import Session, selectinload

from app.agents.graph import run_shopping_graph
from app.agents.nodes.intent_agent import CART_AND_ORDER_INTENTS
from app.agents.state import AgentGraphState
from app.core.config import Settings, get_settings
from app.core.exceptions import AppException
from app.models.shopping import CartItem, ConversationMessage, ShoppingCart, ShoppingSession
from app.models.user import User
from app.schemas.assistant import (
    AssistantChatRequest,
    AssistantChatResponse,
    AssistantIntent,
    AssistantSessionMetadata,
    AssistantSessionRead,
    ConversationMessageRead,
    GeminiExtractedRequirements,
)
from app.schemas.product import ProductRead
from app.services.gemini_service import GeminiService


def _get_user_session(
    db: Session,
    *,
    user_id: uuid.UUID,
    session_id: uuid.UUID,
) -> ShoppingSession:
    stmt = (
        select(ShoppingSession)
        .options(selectinload(ShoppingSession.messages))
        .where(
            ShoppingSession.id == session_id,
            ShoppingSession.user_id == user_id,
        )
    )
    session = db.scalar(stmt)
    if session is None:
        raise AppException(
            message="Conversation session not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="session_not_found",
        )
    return session


def _resolve_or_create_session(
    db: Session,
    *,
    user: User,
    request: AssistantChatRequest,
) -> ShoppingSession:
    if request.session_id is not None and not request.start_new_session:
        return _get_user_session(
            db,
            user_id=user.id,
            session_id=request.session_id,
        )

    operating_mode = (
        user.preference.operating_mode
        if user.preference is not None
        else "blind_accessibility"
    )
    new_session = ShoppingSession(
        user_id=user.id,
        status="active",
        mode=operating_mode,
        initial_prompt=request.message,
        currency="INR",
        active_requirements={},
    )
    db.add(new_session)
    db.flush()
    new_session.messages = []
    return new_session


def _collect_response_products(state: AgentGraphState) -> List[ProductRead]:
    """Collect deduplicated PostgreSQL ProductRead objects prioritizing selected slots."""
    seen: set[str] = set()
    ordered: List[ProductRead] = []

    for entry in state.get("selected_products") or []:
        prod = entry.get("product")
        if isinstance(prod, dict) and str(prod.get("id")) not in seen:
            seen.add(str(prod.get("id")))
            ordered.append(ProductRead.model_validate(prod))

    for slot_items in (state.get("product_candidates") or {}).values():
        for prod in slot_items:
            if len(ordered) >= 10:
                break
            if isinstance(prod, dict) and str(prod.get("id")) not in seen:
                seen.add(str(prod.get("id")))
                ordered.append(ProductRead.model_validate(prod))

    return ordered


def _parse_optional_decimal(raw: Any) -> Optional[Decimal]:
    if raw is None:
        return None
    try:
        return Decimal(str(raw))
    except Exception:
        return None


def process_chat_turn(
    db: Session,
    *,
    user: User,
    request: AssistantChatRequest,
    gemini_service: Optional[GeminiService] = None,
    settings: Optional[Settings] = None,
) -> AssistantChatResponse:
    """Process one shopping conversation turn via the LangGraph multi-agent workflow."""
    cfg = settings or get_settings()
    ai = gemini_service or GeminiService(cfg)

    session = _resolve_or_create_session(db, user=user, request=request)

    recent_limit = max(2, int(cfg.assistant_max_history_messages))
    prior_messages = list(session.messages)[-recent_limit:]
    history_payload = [
        {"role": msg.role, "content": msg.content} for msg in prior_messages
    ]

    prev_req_for_state = dict(session.active_requirements or {})
    has_active_cart_items = bool(
        db.scalar(
            select(CartItem.id)
            .join(ShoppingCart, CartItem.cart_id == ShoppingCart.id)
            .where(
                ShoppingCart.user_id == user.id,
                ShoppingCart.status == "active",
            )
            .limit(1)
        )
    )
    if has_active_cart_items and (
        not prev_req_for_state.get("items")
        or prev_req_for_state.get("intent") in CART_AND_ORDER_INTENTS
    ):
        prev_req_for_state["has_cart_context"] = True

    initial_state: AgentGraphState = {
        "user_id": str(user.id),
        "session_id": str(session.id),
        "language": request.language,
        "original_message": request.message,
        "conversation_history": history_payload,
        "previous_requirements": prev_req_for_state or None,
    }

    graph_result = run_shopping_graph(
        initial_state,
        db=db,
        user=user,
        gemini_service=ai,
        settings=cfg,
        allow_unavailable_fallback=True,
        allow_missing_key_fallback=False,
    )

    requirements = GeminiExtractedRequirements.model_validate(
        graph_result.get("shopping_requirements")
        or {
            "intent": graph_result.get("intent", "unsupported"),
            "message": graph_result.get("final_response", "Processed request."),
            "currency": graph_result.get("currency", "INR"),
        }
    )

    grounded_products = _collect_response_products(graph_result)
    budget_info = graph_result.get("budget_analysis") or {}
    cart_action = graph_result.get("cart_action_result") or {}
    cart_summary = cart_action.get("cart_summary")
    estimated_total = _parse_optional_decimal(budget_info.get("total_cost"))
    if estimated_total is None and isinstance(cart_summary, dict):
        estimated_total = _parse_optional_decimal(cart_summary.get("total_amount"))
    remaining_budget = _parse_optional_decimal(budget_info.get("remaining_budget"))
    budget_feasible = (
        bool(budget_info["is_feasible"])
        if budget_info.get("budget") is not None and "is_feasible" in budget_info
        else None
    )

    final_reply = str(graph_result.get("final_response") or "").strip()
    if not final_reply:
        final_reply = requirements.message

    response_source = (
        "deterministic_fallback"
        if graph_result.get("response_source") == "deterministic_fallback"
        else "gemini"
    )
    fallback_reason = graph_result.get("fallback_reason")
    agent_trace = list(graph_result.get("trace") or [])

    # Persist user and assistant turns safely in PostgreSQL
    user_turn = ConversationMessage(
        session_id=session.id,
        user_id=user.id,
        role="user",
        content=request.message,
        language=request.language,
        intent=requirements.intent,
    )
    assistant_turn = ConversationMessage(
        session_id=session.id,
        user_id=user.id,
        role="assistant",
        content=final_reply,
        language=request.language,
        intent=requirements.intent,
        structured_payload={
            "grounded_product_ids": [str(p.id) for p in grounded_products],
            "estimated_total": str(estimated_total) if estimated_total is not None else None,
            "agent_trace": agent_trace,
            "response_source": response_source,
        },
    )
    db.add(user_turn)
    db.add(assistant_turn)

    prev_active = dict(session.active_requirements or {})
    persisted_req = requirements.model_dump(mode="json")

    selected_entries = graph_result.get("selected_products") or []
    if selected_entries:
        persisted_req["selected_slots"] = [
            {
                "slot_query": entry.get("slot_query"),
                "product": {
                    "id": (entry.get("product") or {}).get("id"),
                    "name": (entry.get("product") or {}).get("name"),
                    "brand": (entry.get("product") or {}).get("brand"),
                    "effective_price": (entry.get("product") or {}).get("effective_price"),
                },
            }
            for entry in selected_entries
        ]
    elif prev_active.get("selected_slots"):
        persisted_req["selected_slots"] = prev_active["selected_slots"]

    if grounded_products:
        persisted_req["last_grounded_products"] = [
            {
                "id": str(p.id),
                "name": p.name,
                "brand": p.brand,
                "effective_price": str(p.effective_price),
            }
            for p in grounded_products
        ]
    elif prev_active.get("last_grounded_products"):
        persisted_req["last_grounded_products"] = prev_active["last_grounded_products"]

    raw_graph_req = graph_result.get("shopping_requirements") or {}
    if "pending_checkout" in raw_graph_req:
        persisted_req["pending_checkout"] = raw_graph_req["pending_checkout"]

    session.active_requirements = persisted_req
    if requirements.budget is not None:
        session.total_budget = requirements.budget

    db.commit()
    db.refresh(session)

    history_count = min(recent_limit, len(prior_messages) + 2)
    valid_intent: AssistantIntent = requirements.intent

    return AssistantChatResponse(
        session_id=session.id,
        message=final_reply,
        intent=valid_intent,
        requirements=requirements,
        requires_clarification=bool(graph_result.get("clarification_required")),
        clarification_question=graph_result.get("clarification_question"),
        products=grounded_products,
        metadata=AssistantSessionMetadata(
            model=cfg.gemini_model,
            grounded_product_count=len(grounded_products),
            estimated_matched_total=estimated_total,
            remaining_budget=remaining_budget,
            history_message_count=history_count,
            source=response_source,  # type: ignore[arg-type]
            ai_generated=(response_source == "gemini"),
            fallback_reason=fallback_reason,
            agent_trace=agent_trace,
            budget_feasible=budget_feasible,
            comparison_summary=list(graph_result.get("comparison_results") or []),
            recommendations=list(graph_result.get("recommendations") or []),
            explanations=list(graph_result.get("explanations") or []),
            retrieval_source=graph_result.get("retrieval_source"),
            cart_summary=cart_summary if isinstance(cart_summary, dict) else None,
            order_data=cart_action.get("order"),
            orders=list(cart_action.get("orders") or []),
            suggested_route=cart_action.get("suggested_route"),
        ),
    )


def list_user_sessions(
    db: Session,
    *,
    user_id: uuid.UUID,
    limit: int = 10,
) -> List[AssistantSessionRead]:
    """Return recent persisted conversation sessions strictly owned by user_id."""
    stmt = (
        select(ShoppingSession)
        .options(selectinload(ShoppingSession.messages))
        .where(ShoppingSession.user_id == user_id)
        .order_by(desc(ShoppingSession.updated_at))
        .limit(limit)
    )
    sessions = db.scalars(stmt).all()
    cfg = get_settings()
    max_msgs = cfg.assistant_max_history_messages

    return [
        AssistantSessionRead(
            id=sess.id,
            user_id=sess.user_id,
            status=sess.status,
            mode=sess.mode,
            initial_prompt=sess.initial_prompt,
            total_budget=sess.total_budget,
            currency=sess.currency,
            active_requirements=sess.active_requirements,
            messages=[
                ConversationMessageRead.model_validate(m)
                for m in sess.messages[-max_msgs:]
            ],
            created_at=sess.created_at,
            updated_at=sess.updated_at,
        )
        for sess in sessions
    ]


def get_user_session_detail(
    db: Session,
    *,
    user_id: uuid.UUID,
    session_id: uuid.UUID,
) -> AssistantSessionRead:
    """Return one user-owned conversation session or raise 404."""
    sess = _get_user_session(db, user_id=user_id, session_id=session_id)
    cfg = get_settings()
    max_msgs = cfg.assistant_max_history_messages
    return AssistantSessionRead(
        id=sess.id,
        user_id=sess.user_id,
        status=sess.status,
        mode=sess.mode,
        initial_prompt=sess.initial_prompt,
        total_budget=sess.total_budget,
        currency=sess.currency,
        active_requirements=sess.active_requirements,
        messages=[
            ConversationMessageRead.model_validate(m)
            for m in sess.messages[-max_msgs:]
        ],
        created_at=sess.created_at,
        updated_at=sess.updated_at,
    )
