"""RAG Retrieval Agent: queries FAISS vector store and curated knowledge safely."""

from decimal import Decimal
from typing import Any, Dict, List, Optional
import uuid

from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.agents.nodes import append_error, complete_node, enter_node
from app.agents.state import AgentGraphState
from app.rag.rag_service import RagService
from app.services.personalization_service import get_recommendation_preferences
from app.services.recommendation_service import (
    _extract_query_spec_terms,
    _query_requests_missing_hardware_type,
    get_shared_rag_service,
)


def run_rag_retrieval_agent(
    state: AgentGraphState,
    *,
    db: Optional[Session],
    rag_service: Optional[RagService] = None,
) -> Dict[str, Any]:
    """Retrieve semantic FAISS matches and verified knowledge evidence."""
    base = enter_node(state, "rag_retrieval_agent")
    if db is None:
        errors = append_error(
            state,
            code="database_unavailable",
            message="Database unavailable for RAG retrieval.",
        )
        complete_node("rag_retrieval_agent", summary="database_unavailable")
        return {
            **base,
            "rag_results": [],
            "knowledge_notices": [],
            "retrieval_source": "unavailable",
            "errors": errors,
        }

    rag = rag_service or get_shared_rag_service()
    understanding = state.get("query_understanding") or {}
    semantic_query = str(
        understanding.get("semantic_query") or state.get("original_message") or ""
    )

    # Enrich personalization query ONLY when explicitly requested ("my previous shopping preferences")
    user_id_raw = state.get("user_id")
    if understanding.get("use_personalization") and user_id_raw and "preference" in state.get("original_message", "").lower():
        try:
            prefs = get_recommendation_preferences(db, user_id=uuid.UUID(str(user_id_raw)))
            extra = (
                prefs.preferred_categories[:2]
                + prefs.preferred_brands[:2]
                + prefs.contextual_signals.purchased_categories[:2]
            )
            if extra:
                semantic_query = f"{semantic_query} {' '.join(extra)}"
        except Exception:
            pass

    target_product_id = (
        understanding.get("target_product_id")
        if state.get("intent") == "explain_recommendation"
        else None
    )
    exclude_product_id = understanding.get("exclude_product_id")
    budget_raw = state.get("budget")
    max_price: Optional[Decimal] = None
    if budget_raw is not None:
        try:
            max_price = Decimal(str(budget_raw))
        except Exception:
            max_price = None

    try:
        bundle = rag.search_grounded_evidence(
            db,
            query=semantic_query,
            requested_terms=_extract_query_spec_terms(semantic_query),
            top_k=8,
            product_id=str(target_product_id) if target_product_id else None,
            exclude_product_id=str(exclude_product_id) if exclude_product_id else None,
            # Fetch unfiltered first so budget overruns still yield cheaper alternatives
            max_price=None,
        )
    except SQLAlchemyError as exc:
        errors = append_error(state, code="database_unavailable", message=str(exc))
        complete_node("rag_retrieval_agent", summary="database_unavailable")
        return {
            **base,
            "rag_results": [],
            "knowledge_notices": [],
            "retrieval_source": "unavailable",
            "errors": errors,
        }

    notices: List[str] = [
        ev.snippet for ev in bundle.retrieval.general_knowledge if ev.snippet
    ]
    missing_hw = _query_requests_missing_hardware_type(
        state.get("original_message", ""),
        bundle.retrieval.matches,
        notices,
    )
    matches = bundle.retrieval.matches
    if missing_hw:
        notices.insert(0, missing_hw)
        # Keep only notices and do not promote unrelated items as matching phones
        matches = []

    serialized: List[Dict[str, Any]] = []
    for match in matches:
        pid_str = str(match.product.id)
        prod_dict = match.product.model_dump(mode="json")
        prod_dict["effective_price"] = str(match.product.effective_price)
        if max_price is not None and match.product.effective_price > max_price:
            prod_dict["_exceeds_budget"] = True
        serialized.append(
            {
                "product": prod_dict,
                "score": match.score,
                "retrieval_source": match.retrieval_source,
                "confidence": rag.evidence_confidence(match),
                "verified_specifications": bundle.verified_specs_by_product.get(pid_str) or {},
                "missing_specifications": bundle.missing_specs_by_product.get(pid_str) or [],
                "evidence": [
                    {
                        "doc_id": ev.doc_id,
                        "title": ev.title,
                        "snippet": ev.snippet[:320],
                        "source": ev.source,
                        "source_type": ev.source_type,
                        "use_cases": ev.use_cases,
                        "advantages": ev.advantages,
                        "limitations": ev.limitations,
                    }
                    for ev in match.evidence
                ],
            }
        )

    complete_node(
        "rag_retrieval_agent",
        summary=f"matches={len(serialized)} source={bundle.retrieval.retrieval_source}",
    )
    return {
        **base,
        "rag_results": serialized,
        "knowledge_notices": list(dict.fromkeys(notices)),
        "retrieval_source": bundle.retrieval.retrieval_source,
    }
