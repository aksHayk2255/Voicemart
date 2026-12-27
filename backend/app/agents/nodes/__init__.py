"""Shared logging and state helper utilities for LangGraph agent nodes."""

from decimal import Decimal
import logging
from typing import Any, Dict, List

from app.agents.state import AgentGraphState

logger = logging.getLogger("app.agents")


def enter_node(state: AgentGraphState, node_name: str) -> Dict[str, Any]:
    """Emit structured entry log and return updated trace/step counters."""
    trace = list(state.get("trace") or [])
    trace.append(node_name)
    step_count = int(state.get("step_count") or 0) + 1
    logger.info(
        "agent_node_entered node=%s step=%d session_id=%s",
        node_name,
        step_count,
        state.get("session_id", ""),
    )
    return {
        "trace": trace,
        "step_count": step_count,
    }


def complete_node(node_name: str, *, summary: str) -> None:
    """Emit structured completion log without logging sensitive user/secret data."""
    logger.info("agent_node_completed node=%s summary=%s", node_name, summary)


def to_decimal(raw: Any, default: Decimal = Decimal("0.00")) -> Decimal:
    """Safely convert numeric or string values into Decimal."""
    if raw is None:
        return default
    try:
        return Decimal(str(raw))
    except Exception:
        return default


def append_error(
    state: AgentGraphState,
    *,
    code: str,
    message: str,
) -> List[Dict[str, str]]:
    """Return a copied error list with a new structured error entry."""
    errors = list(state.get("errors") or [])
    errors.append({"code": code, "message": message})
    return errors
