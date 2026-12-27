# VoiceMart AI — LangGraph Multi-Agent Orchestration (Phases 8–10)

## Overview

VoiceMart AI uses a bounded **LangGraph `StateGraph`** (`langgraph==1.3.4`) under `backend/app/agents/` to coordinate multi-step natural language understanding, PostgreSQL product retrieval, comparison, deterministic `Decimal` budget checking, optimization recommendations, and TalkBack-friendly response generation.

```text
START
  │
  ▼
intent_agent
  │
  ├──(add_to_cart / remove_from_cart / update_cart_quantity / view_cart / cart_total / checkout / order_history / order_status / cancel_order)
  │     └──► cart_order_agent ──► response_agent ──► END
  ├──(recommendation_request / explain_recommendation)
  │     └──► query_understanding_agent ──► rag_retrieval_agent ──► product_grounding_agent ──► recommendation_agent ──► [budget_agent] ──► explanation_agent ──► response_agent ──► END
  │
  ▼
requirement_agent
  │
  ├──(clarification_required / general_help / no items)────────────────────────► response_agent ──► END
  │
  ▼
product_search_agent (PostgreSQL via ProductService)
  │
  ├──(DB error / empty results / unbudgeted single search)─────────────────────► response_agent ──► END
  ├──(budgeted single search)─────────────────────────► budget_agent ──────────► response_agent ──► END
  │
  ▼ (multi-item planning / comparison / cheaper / replace)
comparison_agent
  │
  ▼
budget_agent (Decimal arithmetic)
  │
  ├──(budget overrun OR out-of-stock w/ alt AND reval_count < max_budget_retries)──► recommendation_agent ──► budget_agent
  │
  ▼
response_agent (Gemini grounded prose OR deterministic fallback formatter)
  │
  ▼
END
```

## Shared Graph State (`AgentGraphState`)
Defined in `backend/app/agents/state.py` (`TypedDict`):
- Session & Context: `user_id`, `session_id`, `language`, `original_message`, `conversation_history`, `previous_requirements`
- Extracted Intent & Constraints: `intent`, `intent_source`, `shopping_requirements`, `budget` (Decimal string), `currency`
- Grounded Outputs: `product_candidates`, `selected_products`, `comparison_results`, `budget_analysis`, `recommendations`, `query_understanding`, `rag_results`, `knowledge_notices`, `retrieval_source`, `explanations`, `cart_action_result`
- Control & Safety: `clarification_required`, `clarification_question`, `errors`, `final_response`, `response_source`, `fallback_reason`, `trace`, `step_count`, `budget_revaluation_count`, `max_iterations`, `max_budget_retries`

Credentials, JWT tokens, and database handles are never placed inside graph state.

## Specialized Agent Responsibilities
1. **`IntentAgent` (`nodes/intent_agent.py`)**: Fast deterministic classification for clear intents (`general_help`, `budget_inquiry`, `comparison_request`, `replace_item`, `cheaper_alternatives`, `product_search`, `shopping_request`) to minimize extra Gemini calls.
2. **`RequirementAgent` (`nodes/requirement_agent.py`)**: Calls `GeminiService.extract_shopping_requirements` (or handles deterministic removals/help) and merges multi-turn context (`Only show ASUS`, `Remove the lamp`, `Replace the chair`, `Can I get all these products under ₹8,000?`, `What is my remaining budget?`).
3. **`ProductSearchAgent` (`nodes/product_search_agent.py`)**: Queries PostgreSQL via `ProductService` using category UUIDs, search terms, brands, `max_price`, and availability filters. Never invents products or trusts model prices.
4. **`ComparisonAgent` (`nodes/comparison_agent.py`)**: Compares real DB candidates across effective price, discounts, brand, availability, and specifications without fabricating missing specs.
5. **`BudgetAgent` (`nodes/budget_agent.py`)**: Performs exact `Decimal` cost, remaining budget, overrun, and potential savings calculations.
6. **`RecommendationAgent` (`nodes/recommendation_agent.py`)**: Recommends and applies lower-cost or in-stock database alternatives when over budget or unavailable, triggering a bounded single re-evaluation cycle through `BudgetAgent`.
7. **`ResponseAgent` (`nodes/response_agent.py`)**: Uses `GeminiService.compose_grounded_response` when configured and healthy, or switches transparently to `deterministic_response_formatter` (`response_source="deterministic_fallback"`) if Gemini or the database is unavailable.
8. **`CartOrderAgent` (`nodes/cart_order_agent.py`)**: Executes authenticated PostgreSQL cart & order actions (`add_to_cart`, `remove_from_cart`, `update_cart_quantity`, `view_cart`, `cart_total`, `checkout`, `order_history`, `order_status`, `cancel_order`), resolving contextual item references from session state (`selected_slots`, `last_grounded_products`) and enforcing an explicit voice confirmation gate (`pending_checkout`) before creating orders.
9. **`QueryUnderstandingAgent` (`nodes/query_understanding_agent.py`)**: Extracts use cases (`programming`, `long working hours`), budget caps, contextual references, and explicit personalization triggers.
10. **`RagRetrievalAgent` (`nodes/rag_retrieval_agent.py`)**: Executes FAISS semantic search + verified `ProductKnowledgeDocument` lookup with automatic PostgreSQL fallback.
11. **`ProductGroundingAgent` (`nodes/product_grounding_agent.py`)**: Re-queries PostgreSQL to verify live prices, discounts, active flags, and stock quantities for retrieved matches.
12. **`ExplanationAgent` (`nodes/explanation_agent.py`)**: Builds structured explanations disclosing verified specs, missing specs, limitations, and traceable sources without inventing missing data.

## Loop & Error Safeguards
- Maximum steps enforced by both conditional routing checks and LangGraph `recursion_limit = settings.agent_max_iterations` (default `14`).
- Optimization loop capped by `settings.agent_max_budget_retries` (default `1`).
- `GraphRecursionError`, `gemini_unavailable`, and `database_unavailable` failures degrade safely without claiming AI success or inventing product data.
