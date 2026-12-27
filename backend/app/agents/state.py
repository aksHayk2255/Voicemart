"""Typed shared graph state definitions for Phase 8 LangGraph multi-agent orchestration."""

from typing import Any, Dict, List, Optional, TypedDict


class AgentGraphState(TypedDict, total=False):
    """Shared state passed between LangGraph shopping assistant nodes.

    Only non-sensitive identifiers, catalog DTOs, and deterministic metrics are stored here.
    Credentials, API keys, JWTs, and database sessions are never placed in graph state.
    """

    user_id: str
    session_id: str
    language: str
    original_message: str
    conversation_history: List[Dict[str, str]]
    previous_requirements: Optional[Dict[str, Any]]

    intent: str
    intent_source: str  # "deterministic" | "gemini"
    shopping_requirements: Dict[str, Any]
    budget: Optional[str]  # Stringified Decimal for exact arithmetic
    currency: str

    product_candidates: Dict[str, List[Dict[str, Any]]]
    selected_products: List[Dict[str, Any]]
    comparison_results: List[Dict[str, Any]]
    budget_analysis: Dict[str, Any]
    recommendations: List[Dict[str, Any]]
    cart_action_result: Dict[str, Any]

    # Phase 10 RAG & Explainable Recommendation state
    query_understanding: Dict[str, Any]
    rag_results: List[Dict[str, Any]]
    knowledge_notices: List[str]
    retrieval_source: str
    explanations: List[Dict[str, Any]]

    # Phase 11 Product Intelligence & Price Observation state
    price_intelligence: Dict[str, Any]

    clarification_required: bool
    clarification_question: Optional[str]
    errors: List[Dict[str, str]]

    final_response: str
    response_source: str  # "gemini" | "deterministic_fallback"
    fallback_reason: Optional[str]

    trace: List[str]
    step_count: int
    budget_revaluation_count: int
    max_iterations: int
    max_budget_retries: int
