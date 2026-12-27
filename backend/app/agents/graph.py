"""LangGraph StateGraph workflow for multi-agent VoiceMart AI shopping orchestration."""

import logging
import time
from typing import Any, Dict, Optional

from langgraph.errors import GraphRecursionError
from langgraph.graph import END, START, StateGraph
from sqlalchemy.orm import Session

from app.agents.nodes.budget_agent import run_budget_agent
from app.agents.nodes.cart_order_agent import run_cart_order_agent
from app.agents.nodes.catalog_intelligence_agent import run_catalog_intelligence_agent
from app.agents.nodes.comparison_agent import run_comparison_agent
from app.agents.nodes.explanation_agent import run_explanation_agent
from app.agents.nodes.intent_agent import CART_AND_ORDER_INTENTS, run_intent_agent
from app.agents.nodes.product_grounding_agent import run_product_grounding_agent
from app.agents.nodes.product_search_agent import run_product_search_agent
from app.agents.nodes.query_understanding_agent import run_query_understanding_agent
from app.agents.nodes.rag_retrieval_agent import run_rag_retrieval_agent
from app.agents.nodes.recommendation_agent import run_recommendation_agent
from app.agents.nodes.requirement_agent import run_requirement_agent
from app.agents.nodes.response_agent import (
    deterministic_response_formatter,
    run_response_agent,
)
from app.agents.state import AgentGraphState
from app.core.config import Settings, get_settings
from app.core.exceptions import AppException
from app.models.user import User
from app.services.gemini_service import GeminiService

logger = logging.getLogger("app.agents")


def route_after_intent(state: AgentGraphState) -> str:
    """Route cart/order commands, RAG recommendations, or standard requirement flow."""
    intent = state.get("intent")
    if intent in CART_AND_ORDER_INTENTS:
        return "cart_order_agent"
    if intent in ("price_history_inquiry", "availability_verification"):
        return "catalog_intelligence_agent"
    if intent in ("recommendation_request", "explain_recommendation"):
        return "query_understanding_agent"
    return "requirement_agent"


def route_after_requirements(state: AgentGraphState) -> str:
    """Route directly to ResponseAgent for clarification/help, or enter catalog pipeline."""
    if state.get("clarification_required"):
        return "response_agent"

    intent = state.get("intent", "product_search")
    req = state.get("shopping_requirements") or {}
    items = req.get("items") or []

    if intent in ("general_help", "unsupported", "clarification_needed") or not items:
        return "response_agent"

    if int(state.get("step_count") or 0) >= int(state.get("max_iterations") or 10) - 1:
        return "response_agent"

    return "product_search_agent"


def route_after_product_search(state: AgentGraphState) -> str:
    """Skip heavier comparison/budget nodes when DB failed or on unbudgeted direct search."""
    errors = state.get("errors") or []
    if any(e.get("code") == "database_unavailable" for e in errors):
        return "response_agent"

    if int(state.get("step_count") or 0) >= int(state.get("max_iterations") or 10) - 1:
        return "response_agent"

    selected = state.get("selected_products") or []
    if not selected:
        return "response_agent"

    intent = state.get("intent", "product_search")
    has_budget = state.get("budget") is not None

    # Direct single-item search without a budget constraint skips comparison/budget/recommendation
    if intent == "product_search" and len(selected) <= 1 and not has_budget:
        return "response_agent"

    # Single-item search WITH a budget constraint evaluates budget feasibility directly
    if intent == "product_search" and len(selected) <= 1 and has_budget:
        return "budget_agent"

    return "comparison_agent"


def route_after_budget(state: AgentGraphState) -> str:
    """Trigger RecommendationAgent on budget overruns, or ExplanationAgent for RAG turns."""
    if state.get("intent") in ("recommendation_request", "explain_recommendation"):
        return "explanation_agent"

    step_count = int(state.get("step_count") or 0)
    max_iters = int(state.get("max_iterations") or 10)
    if step_count >= max_iters - 2:
        return "response_agent"

    reval_count = int(state.get("budget_revaluation_count") or 0)
    max_retries = int(state.get("max_budget_retries") or 1)
    if reval_count >= max_retries:
        return "response_agent"

    budget_analysis = state.get("budget_analysis") or {}
    if budget_analysis.get("optimization_needed"):
        return "recommendation_agent"

    return "response_agent"


def route_after_recommendation(state: AgentGraphState) -> str:
    """In Phase 10 RAG turns route cleanly to ExplanationAgent/BudgetAgent; in Phase 8 re-check budget."""
    if state.get("intent") in ("recommendation_request", "explain_recommendation"):
        if state.get("budget") is not None and (state.get("selected_products") or []):
            return "budget_agent"
        return "explanation_agent"
    return "budget_agent"


def build_shopping_graph(
    *,
    db: Optional[Session],
    gemini_service: Optional[GeminiService],
    user: Optional[User] = None,
    allow_unavailable_fallback: bool = True,
    allow_missing_key_fallback: bool = False,
):
    """Build and compile the LangGraph StateGraph binding runtime DB & AI services."""
    graph = StateGraph(AgentGraphState)

    graph.add_node(
        "intent_agent",
        lambda state: run_intent_agent(state, gemini_service=gemini_service),
    )
    graph.add_node(
        "cart_order_agent",
        lambda state: run_cart_order_agent(state, db=db, user=user),
    )
    graph.add_node(
        "catalog_intelligence_agent",
        lambda state: run_catalog_intelligence_agent(state, db=db),
    )
    graph.add_node(
        "requirement_agent",
        lambda state: run_requirement_agent(
            state,
            gemini_service=gemini_service,
            allow_unavailable_fallback=allow_unavailable_fallback,
            allow_missing_key_fallback=allow_missing_key_fallback,
        ),
    )
    graph.add_node(
        "product_search_agent",
        lambda state: run_product_search_agent(state, db=db),
    )
    graph.add_node("comparison_agent", run_comparison_agent)
    graph.add_node("budget_agent", run_budget_agent)
    graph.add_node(
        "recommendation_agent",
        lambda state: run_recommendation_agent(state, db=db),
    )
    graph.add_node("query_understanding_agent", run_query_understanding_agent)
    graph.add_node(
        "rag_retrieval_agent",
        lambda state: run_rag_retrieval_agent(state, db=db),
    )
    graph.add_node(
        "product_grounding_agent",
        lambda state: run_product_grounding_agent(state, db=db),
    )
    graph.add_node("explanation_agent", run_explanation_agent)
    graph.add_node(
        "response_agent",
        lambda state: run_response_agent(state, gemini_service=gemini_service),
    )

    graph.add_edge(START, "intent_agent")
    graph.add_conditional_edges(
        "intent_agent",
        route_after_intent,
        {
            "cart_order_agent": "cart_order_agent",
            "catalog_intelligence_agent": "catalog_intelligence_agent",
            "query_understanding_agent": "query_understanding_agent",
            "requirement_agent": "requirement_agent",
        },
    )
    graph.add_edge("catalog_intelligence_agent", "response_agent")
    graph.add_edge("query_understanding_agent", "rag_retrieval_agent")
    graph.add_edge("rag_retrieval_agent", "product_grounding_agent")
    graph.add_edge("product_grounding_agent", "recommendation_agent")
    graph.add_edge("explanation_agent", "response_agent")
    graph.add_edge("cart_order_agent", "response_agent")
    graph.add_conditional_edges(
        "requirement_agent",
        route_after_requirements,
        {
            "product_search_agent": "product_search_agent",
            "response_agent": "response_agent",
        },
    )
    graph.add_conditional_edges(
        "product_search_agent",
        route_after_product_search,
        {
            "comparison_agent": "comparison_agent",
            "budget_agent": "budget_agent",
            "response_agent": "response_agent",
        },
    )
    graph.add_edge("comparison_agent", "budget_agent")
    graph.add_conditional_edges(
        "budget_agent",
        route_after_budget,
        {
            "recommendation_agent": "recommendation_agent",
            "explanation_agent": "explanation_agent",
            "response_agent": "response_agent",
        },
    )
    graph.add_conditional_edges(
        "recommendation_agent",
        route_after_recommendation,
        {
            "budget_agent": "budget_agent",
            "explanation_agent": "explanation_agent",
        },
    )
    graph.add_edge("response_agent", END)

    return graph.compile()


def run_shopping_graph(
    initial_state: AgentGraphState,
    *,
    db: Optional[Session],
    gemini_service: Optional[GeminiService],
    user: Optional[User] = None,
    settings: Optional[Settings] = None,
    allow_unavailable_fallback: bool = True,
    allow_missing_key_fallback: bool = False,
) -> AgentGraphState:
    """Execute the compiled LangGraph workflow with iteration bounds and observability."""
    cfg = settings or get_settings()
    max_iterations = max(1, int(initial_state.get("max_iterations") or cfg.agent_max_iterations))
    max_budget_retries = max(
        0,
        int(
            initial_state.get("max_budget_retries")
            if initial_state.get("max_budget_retries") is not None
            else cfg.agent_max_budget_retries
        ),
    )

    state_input: AgentGraphState = {
        "currency": "INR",
        "language": "en-IN",
        "trace": [],
        "errors": [],
        "recommendations": [],
        "comparison_results": [],
        "selected_products": [],
        "product_candidates": {},
        "budget_analysis": {},
        "step_count": 0,
        "budget_revaluation_count": 0,
        "max_iterations": max_iterations,
        "max_budget_retries": max_budget_retries,
        **initial_state,
    }

    session_id = state_input.get("session_id", "")
    started_at = time.monotonic()
    logger.info(
        "graph_execution_started session_id=%s max_iterations=%d language=%s",
        session_id,
        max_iterations,
        state_input.get("language", "en-IN"),
    )

    compiled = build_shopping_graph(
        db=db,
        gemini_service=gemini_service,
        user=user,
        allow_unavailable_fallback=allow_unavailable_fallback,
        allow_missing_key_fallback=allow_missing_key_fallback,
    )

    try:
        result: AgentGraphState = compiled.invoke(
            state_input,
            config={"recursion_limit": max_iterations},
        )
        elapsed_ms = int((time.monotonic() - started_at) * 1000)
        logger.info(
            "graph_execution_completed session_id=%s trace=%s steps=%d source=%s duration_ms=%d",
            session_id,
            ",".join(result.get("trace") or []),
            int(result.get("step_count") or 0),
            result.get("response_source", "unknown"),
            elapsed_ms,
        )
        return result
    except GraphRecursionError:
        logger.error(
            "graph_execution_failed session_id=%s error_code=max_iterations_exceeded",
            session_id,
        )
        errors = list(state_input.get("errors") or [])
        errors.append(
            {
                "code": "max_iterations_exceeded",
                "message": "Workflow stopped after reaching maximum iteration limit.",
            }
        )
        fallback_state: AgentGraphState = {
            **state_input,
            "errors": errors,
            "fallback_reason": "max_iterations_exceeded",
            "response_source": "deterministic_fallback",
        }
        fallback_state["final_response"] = (
            "I reached the maximum planning steps for this request. "
            + deterministic_response_formatter(fallback_state)
        )
        return fallback_state
    except AppException as exc:
        logger.warning(
            "graph_execution_failed session_id=%s error_code=%s",
            session_id,
            exc.error_code,
        )
        raise
    except Exception:
        logger.exception(
            "graph_execution_failed session_id=%s error_code=unexpected_graph_error",
            session_id,
        )
        raise
