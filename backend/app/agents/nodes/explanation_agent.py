"""Explanation Agent: builds transparent, evidence-cited explanations & spec gap disclosures."""

from typing import Any, Dict, List

from app.agents.nodes import complete_node, enter_node
from app.agents.state import AgentGraphState


def run_explanation_agent(state: AgentGraphState) -> Dict[str, Any]:
    """Assemble grounded reasons, missing spec notices, and provenance for recommended items."""
    base = enter_node(state, "explanation_agent")
    recs = list(state.get("recommendations") or [])
    notices = list(state.get("knowledge_notices") or [])

    explanations: List[Dict[str, Any]] = []
    for rec in recs[:3]:
        prod = rec.get("recommended_product") or {}
        if not prod:
            continue
        missing = list(rec.get("missing_specifications") or [])
        verified_specs = dict(rec.get("relevant_specifications") or {})
        limitations = list(rec.get("known_limitations") or [])
        sources = list(rec.get("sources") or [])

        spec_summary = (
            ", ".join(f"{k}: {v}" for k, v in list(verified_specs.items())[:3])
            if verified_specs
            else "No structured technical spec sheet recorded."
        )
        missing_note = (
            f" Missing catalog specs: {', '.join(missing[:3])}."
            if missing
            else ""
        )
        summary_line = (
            f"{prod.get('name')} (₹{prod.get('effective_price')}, "
            f"{prod.get('availability_status')}). {rec.get('reason', '')} "
            f"Specs: {spec_summary}.{missing_note}"
        ).strip()

        explanations.append(
            {
                "product_id": str(prod.get("id") or ""),
                "product_name": prod.get("name"),
                "current_price": str(prod.get("effective_price") or prod.get("price") or "0"),
                "availability": prod.get("availability_status"),
                "summary": summary_line,
                "relevant_specifications": verified_specs,
                "missing_specifications": missing,
                "known_limitations": limitations,
                "sources": sources,
                "confidence": rec.get("confidence", "medium"),
            }
        )

    complete_node(
        "explanation_agent",
        summary=f"explanations={len(explanations)} notices={len(notices)}",
    )
    return {
        **base,
        "explanations": explanations,
    }
